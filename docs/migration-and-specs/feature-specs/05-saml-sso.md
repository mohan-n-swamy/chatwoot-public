---
date: 2026-04-12
plan_id: F5
title: "Feature Spec: SAML SSO"
status: draft
track: overlay
wall_clock_hours: 20
risk_level: medium
dependencies:
  - "00-master-plan.md (locked)"
  - "02-custom-roles.md (SAML role mapping to custom roles)"
  - "04-testing-strategy.md (test patterns)"
  - "Gemfile: omniauth-saml, devise-saml-authenticatable gems added"
feeds_into:
  - "01-multi-agent-execution.md (Sonnet loop config)"
  - "03-pr-workflow.md (PR: feature/saml-sso)"
branch: feature/saml-sso
parent: "[[00-master-plan]]"
manual_test_required: true
manual_test_target: "Google Workspace SAML (Self-Hosted Organization's IdP)"
---

# Feature Spec: SAML SSO

**Purpose:** Allow Self-Hosted Organization agents to log in via their existing Google Workspace identity. Admin configures SAML settings per account. Login flow redirects to IdP, callback creates/updates the user and signs them in.

**Gems:**
- `omniauth-saml` (MIT) — OmniAuth strategy for SAML
- `devise-saml-authenticatable` (MIT) — Devise module that integrates SAML with Devise's auth flow

**Reference (read-only, do NOT copy):** `../chatwoot-upstream/enterprise/app/models/account_saml_settings.rb`, `enterprise/app/services/enterprise/saml_user_builder.rb`, `enterprise/app/controllers/api/v1/accounts/saml_settings_controller.rb`, `enterprise/app/jobs/saml/`.

**Target IdP:** Google Workspace SAML. Manual testing by Mohan required before production cutover.

---

## 1. Data Model

### 1.1 overlay_saml_settings table

```
db/migrate/<timestamp>_overlay_sso_create_saml_settings.rb

overlay_saml_settings
  id                      :bigint       PK
  sp_entity_id            :string       NOT NULL  -- Service Provider entity ID (e.g., "https://chatwoot.ops.example.org")
  idp_sso_target_url      :string       NOT NULL  -- IdP SSO endpoint URL
  idp_slo_target_url      :string                 -- IdP Single Logout endpoint (optional)
  idp_cert                :text                    -- IdP X.509 certificate (PEM format)
  idp_cert_fingerprint    :string                  -- Alternative: SHA-256 fingerprint of IdP cert
  name_identifier_format  :string       default "urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress"
  attribute_statements    :jsonb        default {}  -- maps SAML attributes to Chatwoot fields
                                                     -- e.g., {"email": ["email"], "name": ["displayName", "name"]}
  default_role            :string       default "agent"  -- role for new users created via SAML
  auto_provision          :boolean      default true    -- create new users on first SAML login?
  enabled                 :boolean      default false
  account_id              :bigint       NOT NULL, FK → accounts, UNIQUE
  created_at              :datetime     NOT NULL
  updated_at              :datetime     NOT NULL

Indexes:
  index_overlay_saml_settings_on_account_id  (account_id) UNIQUE
```

### 1.2 Overlay::SamlSetting model

```ruby
# app/models/overlay/saml_setting.rb
module Overlay
  class SamlSetting < ApplicationRecord
    self.table_name = 'overlay_saml_settings'

    belongs_to :account

    validates :sp_entity_id, presence: true
    validates :idp_sso_target_url, presence: true, format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }
    validates :account_id, uniqueness: true
    validate :cert_or_fingerprint_present

    # Audit trail (depends on F1)
    audited only: [:sp_entity_id, :idp_sso_target_url, :enabled, :auto_provision, :default_role],
           except: [:idp_cert, :idp_cert_fingerprint],  # don't audit cert contents
           associated_with: :account

    encrypts :idp_cert  # Rails 7 encryption for cert at rest

    def saml_options
      {
        assertion_consumer_service_url: "#{sp_entity_id}/auth/saml/callback",
        sp_entity_id: sp_entity_id,
        idp_sso_target_url: idp_sso_target_url,
        idp_slo_target_url: idp_slo_target_url,
        idp_cert: idp_cert,
        idp_cert_fingerprint: idp_cert_fingerprint,
        name_identifier_format: name_identifier_format,
        attribute_statements: attribute_statements
      }.compact
    end

    private

    def cert_or_fingerprint_present
      if idp_cert.blank? && idp_cert_fingerprint.blank?
        errors.add(:base, 'Either IdP certificate or certificate fingerprint must be provided')
      end
    end
  end
end
```

### 1.3 Account association

```ruby
# In app/models/account.rb
has_one :overlay_saml_setting, class_name: 'Overlay::SamlSetting', dependent: :destroy
```

---

## 2. Devise + OmniAuth Configuration

### 2.1 Devise config

```ruby
# config/initializers/overlay_devise_saml.rb

# Add :saml_authenticatable to Devise modules for User
# This is done via a config change, not modifying the User model directly

Devise.setup do |config|
  # OmniAuth SAML strategy — dynamically configured per account
  config.omniauth :saml,
    # These are defaults; actual values come from OverlaySamlSettingsResolver
    setup: ->(env) {
      Overlay::SamlSettingsResolver.new(env).resolve
    }
end
```

### 2.2 OmniAuth SAML strategy setup

```ruby
# app/services/overlay/saml_settings_resolver.rb
module Overlay
  class SamlSettingsResolver
    def initialize(env)
      @env = env
      @request = Rack::Request.new(env)
    end

    def resolve
      account = find_account_from_request
      return unless account

      saml_setting = account.overlay_saml_setting
      return unless saml_setting&.enabled?

      strategy = @env['omniauth.strategy']
      strategy.options.merge!(saml_setting.saml_options)
    end

    private

    def find_account_from_request
      # Account can be identified by:
      # 1. account_id param in the SAML initiation request
      # 2. RelayState param in the callback
      # 3. subdomain (if Chatwoot is configured with subdomains)
      account_id = @request.params['account_id'] ||
                   (@request.params['RelayState'] && JSON.parse(@request.params['RelayState'])['account_id'] rescue nil)

      Account.find_by(id: account_id)
    end
  end
end
```

### 2.3 User model addition

```ruby
# In app/models/user.rb
# === COMMUNITY OVERLAY: SAML SSO (start) ===
devise :omniauthable, omniauth_providers: [:saml]
# === COMMUNITY OVERLAY: SAML SSO (end) ===
```

---

## 3. Service Layer

### 3.1 Overlay::SamlUserBuilder

```ruby
# app/services/overlay/saml_user_builder.rb
module Overlay
  class SamlUserBuilder
    def initialize(auth_hash, account)
      @auth = auth_hash
      @account = account
      @saml_setting = account.overlay_saml_setting
    end

    # Returns [user, account_user] tuple
    def perform
      email = extract_email
      name = extract_name

      user = User.find_by(email: email)

      if user
        # Existing user — update name if changed
        user.update(name: name) if name.present? && user.name != name
        account_user = ensure_account_user(user)
      elsif @saml_setting.auto_provision?
        # New user — create with auto-provision
        user = create_user(email, name)
        account_user = create_account_user(user)
      else
        # Auto-provision disabled — reject login
        raise SamlProvisionError, "User #{email} not found and auto-provisioning is disabled"
      end

      assign_role_from_saml(account_user)
      [user, account_user]
    end

    private

    def extract_email
      @auth.info&.email || @auth.uid
    end

    def extract_name
      @auth.info&.name ||
        @auth.info&.first_name.to_s + ' ' + @auth.info&.last_name.to_s
    end

    def create_user(email, name)
      User.create!(
        email: email,
        name: name.presence || email.split('@').first,
        password: SecureRandom.hex(16),  # random password (user logs in via SAML only)
        confirmed_at: Time.current       # skip email confirmation for SAML users
      )
    end

    def ensure_account_user(user)
      AccountUser.find_or_create_by!(user: user, account: @account) do |au|
        au.role = default_role_enum
      end
    end

    def create_account_user(user)
      AccountUser.create!(
        user: user,
        account: @account,
        role: default_role_enum
      )
    end

    def default_role_enum
      @saml_setting.default_role == 'admin' ? :administrator : :agent
    end

    def assign_role_from_saml(account_user)
      # If the IdP sends a role attribute, map it to a custom role
      saml_role = @auth.extra&.raw_info&.attributes&.dig('role')&.first
      return unless saml_role.present?

      custom_role = Overlay::CustomRole.find_by(account: @account, name: saml_role)
      account_user.update(custom_role: custom_role) if custom_role
    end
  end

  class SamlProvisionError < StandardError; end
end
```

### 3.2 IdP Metadata Parser

```ruby
# app/services/overlay/saml_metadata_parser.rb
module Overlay
  class SamlMetadataParser
    # Parses IdP metadata XML and extracts settings
    def initialize(metadata_xml)
      @xml = metadata_xml
    end

    def parse
      idp = OneLogin::RubySaml::IdpMetadataParser.new
      settings = idp.parse(@xml)

      {
        idp_sso_target_url: settings.idp_sso_target_url,
        idp_slo_target_url: settings.idp_slo_target_url,
        idp_cert: settings.idp_cert,
        idp_cert_fingerprint: settings.idp_cert_fingerprint,
        name_identifier_format: settings.name_identifier_format
      }
    end
  end
end
```

---

## 4. Controller

### 4.1 SAML Settings Controller (admin CRUD)

```ruby
# app/controllers/api/v1/accounts/overlay/saml_settings_controller.rb
module Api::V1::Accounts::Overlay
  class SamlSettingsController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    def show
      # GET /api/v1/accounts/:account_id/overlay/saml_settings
      # Returns current SAML config (without cert contents for security)
    end

    def create
      # POST /api/v1/accounts/:account_id/overlay/saml_settings
      # Body: { sp_entity_id, idp_sso_target_url, idp_cert OR idp_cert_fingerprint, ... }
    end

    def update
      # PATCH /api/v1/accounts/:account_id/overlay/saml_settings
      # Same body as create
    end

    def destroy
      # DELETE /api/v1/accounts/:account_id/overlay/saml_settings
      # Removes SAML config, reverting to password-only auth
    end

    def upload_metadata
      # POST /api/v1/accounts/:account_id/overlay/saml_settings/upload_metadata
      # Body: multipart file upload of IdP metadata XML
      # Parses XML and pre-fills SAML settings fields
    end

    def sp_metadata
      # GET /api/v1/accounts/:account_id/overlay/saml_settings/sp_metadata
      # Returns the SP metadata XML for the admin to upload to their IdP
    end

    private

    def authorize_request
      authorize Overlay::SamlSetting
    end

    def saml_setting_params
      params.require(:saml_setting).permit(
        :sp_entity_id, :idp_sso_target_url, :idp_slo_target_url,
        :idp_cert, :idp_cert_fingerprint, :name_identifier_format,
        :default_role, :auto_provision, :enabled,
        attribute_statements: {}
      )
    end
  end
end
```

### 4.2 SAML Callback Controller

```ruby
# app/controllers/overlay/saml_callbacks_controller.rb
module Overlay
  class SamlCallbacksController < Devise::OmniauthCallbacksController
    def saml
      account = find_account
      auth_hash = request.env['omniauth.auth']

      begin
        user, account_user = Overlay::SamlUserBuilder.new(auth_hash, account).perform
        sign_in(user)

        # Set the account context for the session
        # Redirect to the Chatwoot dashboard
        redirect_to app_url(account)
      rescue Overlay::SamlProvisionError => e
        redirect_to app_login_url, alert: e.message
      rescue StandardError => e
        Rails.logger.error("SAML login failed: #{e.message}")
        redirect_to app_login_url, alert: 'SAML authentication failed'
      end
    end

    def failure
      redirect_to app_login_url, alert: 'SAML authentication failed'
    end

    private

    def find_account
      # Extract account from RelayState or session
      relay_state = params['RelayState']
      account_id = relay_state.present? ? (JSON.parse(relay_state)['account_id'] rescue nil) : session[:saml_account_id]
      Account.find(account_id)
    end

    def app_url(account)
      "/app/accounts/#{account.id}/dashboard"
    end

    def app_login_url
      '/app/login'
    end
  end
end
```

### 4.3 SAML Initiation (login button)

```ruby
# app/controllers/overlay/saml_sessions_controller.rb
module Overlay
  class SamlSessionsController < ApplicationController
    def new
      # GET /auth/overlay_saml?account_id=1
      # Stores account_id in session and redirects to OmniAuth SAML
      account = Account.find(params[:account_id])
      saml_setting = account.overlay_saml_setting

      unless saml_setting&.enabled?
        redirect_to '/app/login', alert: 'SSO is not enabled for this account'
        return
      end

      session[:saml_account_id] = account.id
      relay_state = { account_id: account.id }.to_json

      redirect_to "/auth/saml?RelayState=#{CGI.escape(relay_state)}"
    end
  end
end
```

---

## 5. Routes

```ruby
# config/routes.rb
# === COMMUNITY OVERLAY: SAML SSO (start) ===

# SAML callback route (OmniAuth)
devise_scope :user do
  post '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'
  get '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'  # some IdPs use GET
end

# SAML initiation
get '/auth/overlay_saml', to: 'overlay/saml_sessions#new'

# Account-scoped SAML settings API
namespace :api do
  namespace :v1 do
    resources :accounts, only: [] do
      scope module: :accounts do
        namespace :overlay do
          resource :saml_settings, only: [:show, :create, :update, :destroy] do
            post :upload_metadata
            get :sp_metadata
          end
        end
      end
    end
  end
end
# === COMMUNITY OVERLAY: SAML SSO (end) ===
```

---

## 6. Pundit Policy

```ruby
# app/policies/overlay/saml_setting_policy.rb
module Overlay
  class SamlSettingPolicy < ApplicationPolicy
    def show?
      @account_user.administrator? || @account_user.has_permission?('account_manage')
    end

    def create?
      show?
    end

    def update?
      show?
    end

    def destroy?
      show?
    end

    def upload_metadata?
      show?
    end

    def sp_metadata?
      show?
    end
  end
end
```

---

## 7. Frontend

### 7.1 Component tree

```
app/javascript/dashboard/components-next/overlay/sso/
  SamlSettingsPage.vue            -- main Settings → SSO page
  SamlConfigForm.vue              -- manual config form (entity ID, SSO URL, cert/fingerprint)
  SamlMetadataUpload.vue          -- drag-and-drop XML metadata file upload
  SamlTestButton.vue              -- "Test SSO" button that opens a popup to verify SAML flow
  SamlSpMetadataDownload.vue      -- "Download SP Metadata" button for IdP configuration
  SamlAttributeMapping.vue        -- key-value editor for SAML attribute → Chatwoot field mapping
  useSamlSettings.js              -- composable: CRUD + metadata upload
```

### 7.2 Login page integration

On the Chatwoot login page (`/app/login`), add a conditional "Sign in with SSO" button when the account has SAML enabled. This requires:

```
app/javascript/dashboard/components-next/overlay/sso/
  SsoLoginButton.vue              -- "Sign in with SSO" button on login page
```

The button redirects to `/auth/overlay_saml?account_id=X`.

**Account detection on login:** If Chatwoot is configured with a single account (typical for Self-Hosted Organization), the account_id is known. If multi-account, the login page needs an account selector or the SSO URL includes the account_id.

### 7.3 Pinia store

```
app/javascript/dashboard/store-next/overlay/samlSettings.js
```

State: `{ setting: null, loading: false, testResult: null }`
Actions: `fetchSettings(accountId)`, `saveSettings(accountId, payload)`, `uploadMetadata(accountId, file)`, `deleteSettings(accountId)`, `downloadSpMetadata(accountId)`

### 7.4 Route registration

```javascript
// app/javascript/dashboard/routes/dashboard/settings/overlay/sso.routes.js
export default {
  path: 'overlay-sso',
  name: 'overlay_sso',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/sso/SamlSettingsPage.vue'),
};
```

### 7.5 Settings sidebar entry

```javascript
{
  icon: 'key',
  label: 'SINGLE_SIGN_ON',
  toState: 'overlay_sso',
  toStateName: 'overlay_sso',
  showOnlyToAdmins: true,
}
```

### 7.6 UI behavior

- **SSO Settings page:**
  - Toggle: "Enable SAML SSO" (master switch)
  - Two config modes: "Upload IdP Metadata XML" (recommended) or "Manual Configuration"
  - Manual fields: SP Entity ID (pre-filled with Chatwoot URL), IdP SSO URL, IdP Certificate (textarea) OR Certificate Fingerprint, Name ID Format dropdown, Default Role for new users (agent/admin dropdown), Auto-provision toggle
  - Attribute mapping editor: SAML attribute name → Chatwoot field (email, name, role)
  - "Download SP Metadata" button: generates and downloads the SP metadata XML for upload to the IdP
  - "Test SSO" button: opens a popup window to `/auth/overlay_saml?account_id=X`, shows success/failure
  - Save button

---

## 8. Test Matrix

### 8.1 Model specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/models/saml_setting_spec.rb` | Valid setting with cert saves |
| same | Valid setting with fingerprint saves |
| same | Rejects when both cert and fingerprint are blank |
| same | Rejects invalid URL format |
| same | One setting per account (uniqueness) |
| same | saml_options returns correct hash |
| same | idp_cert is encrypted at rest |

### 8.2 Service specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/services/saml_user_builder_spec.rb` | Existing user logs in — no new user created |
| same | Existing user name updated from SAML |
| same | New user created when auto_provision is true |
| same | Login rejected when auto_provision is false and user not found |
| same | AccountUser created for existing user not in account |
| same | Default role applied to new AccountUser |
| same | SAML role attribute maps to custom role (depends on F2) |
| same | SAML role attribute with unknown role name is ignored |
| same | Email extracted from auth.info.email |
| same | Email falls back to auth.uid |
| `spec/overlay/services/saml_metadata_parser_spec.rb` | Parses Google Workspace metadata XML correctly |
| same | Extracts SSO URL, cert, name ID format |
| same | Handles metadata without SLO URL |
| same | Rejects invalid XML gracefully |

### 8.3 Controller specs

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/controllers/saml_settings_controller_spec.rb` | Admin can create SAML settings |
| same | Admin can update SAML settings |
| same | Admin can delete SAML settings |
| same | Agent gets 403 |
| same | Upload metadata parses XML and returns pre-filled values |
| same | SP metadata endpoint returns valid XML |
| `spec/overlay/controllers/saml_callbacks_controller_spec.rb` | Valid SAML response signs in user and redirects to dashboard |
| same | Invalid SAML response redirects to login with error |
| same | SAML response for disabled account redirects to login |
| same | Auto-provision disabled + unknown user redirects with error |

### 8.4 Frontend specs (Vitest)

| Test file | Test description |
|-----------|-----------------|
| `spec/overlay/frontend/sso/SamlSettingsPage.spec.js` | Renders with enable toggle |
| `spec/overlay/frontend/sso/SamlConfigForm.spec.js` | Form validates required fields |
| `spec/overlay/frontend/sso/SamlMetadataUpload.spec.js` | File upload triggers parse API call |
| `spec/overlay/frontend/sso/SamlAttributeMapping.spec.js` | Key-value pairs editable |

### 8.5 Manual test checklist (Mohan)

| # | Test | Expected result |
|---|------|----------------|
| 1 | Configure Google Workspace as IdP with SP metadata | IdP accepts SP metadata |
| 2 | Click "Sign in with SSO" on login page | Redirects to Google sign-in |
| 3 | Authenticate with Google Workspace account | Returns to Chatwoot dashboard, signed in |
| 4 | New user (not in Chatwoot) with auto_provision=true | User created, signed in |
| 5 | New user with auto_provision=false | Login rejected with message |
| 6 | Existing user with changed name in IdP | Name updated in Chatwoot |
| 7 | Disable SSO and verify password login still works | Password login works |
| 8 | Re-enable SSO and verify both login methods work | Both work |

---

## 9. Edge Cases

1. **Multi-account SAML:** Each account has its own SAML settings. The RelayState carries the account_id through the SAML flow. If RelayState is lost (some IdPs strip it), fall back to session-stored account_id.
2. **Certificate rotation:** When the IdP rotates its certificate, the admin must update the cert/fingerprint in Chatwoot. Add a clear error message when SAML signature validation fails ("IdP certificate may have been rotated").
3. **Clock skew:** SAML assertions have a validity window (typically 5 minutes). Chatwoot's server clock must be synced via NTP. If the clock is off by more than 5 minutes, SAML login will fail silently. Add a server-side check.
4. **Email case sensitivity:** SAML may return "John@ops.example.org" but Chatwoot stores "john@ops.example.org". Normalize email to lowercase before lookup.
5. **Devise token auth vs session auth:** Chatwoot uses `devise_token_auth` for API authentication and session-based auth for the dashboard. The SAML callback should establish a session (not issue a token). Verify the sign_in call creates a valid session.
6. **Logout:** SAML Single Logout (SLO) is optional in v1. If configured, clicking "Sign Out" in Chatwoot should redirect to the IdP's SLO endpoint. If not configured, sign out only clears the Chatwoot session (the IdP session persists).

---

## 10. Upstream Rebase Impact Assessment

**Risk: LOW.**

- **User model** gets `:omniauthable` — single line. Low conflict risk.
- **Account model** gets `has_one :overlay_saml_setting` — single line.
- **New controllers** in `overlay/` namespace — no conflict.
- **Route additions** are in clearly-marked block.
- **Devise initializer** is a separate file (`overlay_devise_saml.rb`) — no conflict with upstream's Devise config.
- **No existing controller or policy modifications** (unlike F2).

**Rebase action:** Verify User model still has `:omniauthable`. Verify routes are still present. Run SAML test suite.

---

## 11. Security Considerations

1. **Certificate validation:** Always validate SAML response signatures against the stored IdP cert/fingerprint. Never skip signature validation.
2. **Assertion replay protection:** `omniauth-saml` handles this via `InResponseTo` and assertion validity windows. Verify this is enabled.
3. **IdP certificate stored encrypted:** Use Rails 7 `encrypts` on the `idp_cert` column. The cert is sensitive — it's used to validate the IdP's identity.
4. **No IdP cert in API responses:** The `show` endpoint should redact `idp_cert` from the JSON response (return `idp_cert_present: true` instead). Only the fingerprint should be visible.
5. **CSRF on callback:** The SAML callback must be excluded from CSRF protection (POST from IdP is cross-origin). OmniAuth handles this, but verify.
6. **Auto-provision risk:** If auto-provision is enabled, anyone with a valid IdP identity can create an account. For Self-Hosted Organization (single-tenant with Google Workspace), this is safe because only Self-Hosted Organization employees have Google Workspace accounts. Document the risk for other deployments.
7. **Password fallback:** Even with SAML enabled, password login should remain available as a fallback (break-glass procedure if the IdP is down). Make this configurable in v2 if Self-Hosted Organization wants to disable password login entirely.
8. **Audit trail:** SAML settings changes are audited (depends on F1). Login events are logged in Chatwoot's existing authentication log.

---

## 12. Definition of Done

- [ ] `omniauth-saml` and `devise-saml-authenticatable` gems added to Gemfile
- [ ] Migration for `overlay_saml_settings` table
- [ ] `Overlay::SamlSetting` model with validations and `idp_cert` encryption
- [ ] `Overlay::SamlSettingsResolver` dynamically configures OmniAuth per account
- [ ] `Overlay::SamlUserBuilder` creates/updates users from SAML responses
- [ ] `Overlay::SamlMetadataParser` parses IdP metadata XML
- [ ] SAML callback controller handles sign-in and provisioning
- [ ] SAML initiation controller redirects to IdP
- [ ] SamlSettingsController with CRUD + metadata upload + SP metadata download
- [ ] SamlSettingPolicy — admin-only
- [ ] Routes registered in clearly-marked overlay block
- [ ] User model has `:omniauthable`
- [ ] Account model has `has_one :overlay_saml_setting`
- [ ] All model specs pass (validation, encryption, uniqueness)
- [ ] All service specs pass (user builder, metadata parser)
- [ ] All controller specs pass (settings CRUD, callback sign-in, error handling)
- [ ] Vue SamlSettingsPage renders in Settings with metadata upload and manual config
- [ ] Vue SsoLoginButton renders on login page when SAML is enabled
- [ ] Vitest frontend specs pass
- [ ] **MANDATORY: Mohan manual test with Google Workspace SAML (full flow)**
- [ ] Email normalization verified (case-insensitive lookup)
- [ ] IdP cert not exposed in API responses
- [ ] `OVERLAY.md` entry written
