# Spec: SAML SSO

You are implementing SAML Single Sign-On for Chatwoot. You read ONLY this file. No other plan docs exist for you.

## Goal

Allow Self-Hosted Organization agents to log in via Google Workspace SAML. Admin configures SAML settings per account. Login redirects to IdP, callback creates/updates the user and signs them in.

## Branch

`feature/saml-sso` (from `community-overlay`)

## Context

Chatwoot community edition has no SSO. We add SAML via two gems: `omniauth-saml` (MIT) and `devise-saml-authenticatable` (MIT).

**Upstream files to READ (not copy):**
- `app/models/user.rb` — Devise model, we add `:omniauthable`
- `app/models/account.rb` — we add `has_one :overlay_saml_setting`
- `config/initializers/devise.rb` — existing Devise config (do NOT modify; use separate initializer)
- `config/routes.rb` — existing routes (add clearly-marked SAML block)

**All new code goes in `overlay/` tree or uses `Overlay::` namespace.**

**IMPORTANT: Real IdP round-trip testing (Google Workspace SAML) must be done by Mohan manually. Sonnet cannot test this. Write automated tests using OmniAuth test mode mocks only.**

---

## Step-by-step implementation order (TDD)

Do these IN ORDER. Write tests BEFORE implementation for each step.

### Step 1: Add gems to Gemfile

```ruby
# Gemfile — add these:
gem 'omniauth-saml', '~> 2.1'
gem 'devise-saml-authenticatable', '~> 1.9'
```

Run `bundle install`.

### Step 2: Migration — overlay_saml_settings table

```ruby
# overlay/db/migrate/YYYYMMDDHHMMSS_overlay_sso_create_saml_settings.rb
class OverlaySsoCreateSamlSettings < ActiveRecord::Migration[7.0]
  def change
    create_table :overlay_saml_settings do |t|
      t.string  :sp_entity_id,            null: false
      t.string  :idp_sso_target_url,      null: false
      t.string  :idp_slo_target_url
      t.text    :idp_cert
      t.string  :idp_cert_fingerprint
      t.string  :name_identifier_format,  default: 'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress'
      t.jsonb   :attribute_statements,    default: {}
      t.string  :default_role,            default: 'agent'
      t.boolean :auto_provision,          default: true
      t.boolean :enabled,                 default: false
      t.bigint  :account_id,             null: false

      t.timestamps
    end

    add_index :overlay_saml_settings, :account_id, unique: true
    add_foreign_key :overlay_saml_settings, :accounts
  end
end
```

### Step 3: Overlay::SamlSetting model

```ruby
# overlay/app/models/overlay/saml_setting.rb
module Overlay
  class SamlSetting < ApplicationRecord
    self.table_name = 'overlay_saml_settings'

    belongs_to :account

    validates :sp_entity_id, presence: true
    validates :idp_sso_target_url, presence: true,
              format: { with: URI::DEFAULT_PARSER.make_regexp(%w[http https]) }
    validates :account_id, uniqueness: true
    validate :cert_or_fingerprint_present

    encrypts :idp_cert  # Rails 7 encryption at rest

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

Add association to Account model:
```ruby
# In app/models/account.rb — add:
has_one :overlay_saml_setting, class_name: 'Overlay::SamlSetting', dependent: :destroy
```

### Step 4: Devise + OmniAuth configuration

Create a SEPARATE initializer (do NOT modify upstream's devise.rb):

```ruby
# overlay/config/initializers/overlay_devise_saml.rb
Devise.setup do |config|
  config.omniauth :saml,
    setup: ->(env) {
      Overlay::SamlSettingsResolver.new(env).resolve
    }
end
```

Add `:omniauthable` to User model:
```ruby
# In app/models/user.rb — add to the devise line:
devise :omniauthable, omniauth_providers: [:saml]
```

### Step 5: SamlSettingsResolver (dynamic per-account config)

```ruby
# overlay/app/services/overlay/saml_settings_resolver.rb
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
      account_id = @request.params['account_id'] ||
                   parse_relay_state_account_id
      Account.find_by(id: account_id)
    end

    def parse_relay_state_account_id
      relay_state = @request.params['RelayState']
      return nil unless relay_state.present?

      JSON.parse(relay_state)['account_id']
    rescue JSON::ParserError
      nil
    end
  end
end
```

### Step 6: SamlUserBuilder service

This creates or updates users from SAML responses.

```ruby
# overlay/app/services/overlay/saml_user_builder.rb
module Overlay
  class SamlUserBuilder
    def initialize(auth_hash, account)
      @auth = auth_hash
      @account = account
      @saml_setting = account.overlay_saml_setting
    end

    # Returns [user, account_user] tuple
    def perform
      email = extract_email.downcase  # IMPORTANT: normalize to lowercase
      name = extract_name

      user = User.find_by(email: email)

      if user
        user.update(name: name) if name.present? && user.name != name
        account_user = ensure_account_user(user)
      elsif @saml_setting.auto_provision?
        user = create_user(email, name)
        account_user = create_account_user(user)
      else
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
        [@auth.info&.first_name, @auth.info&.last_name].compact.join(' ')
    end

    def create_user(email, name)
      User.create!(
        email: email,
        name: name.presence || email.split('@').first,
        password: SecureRandom.hex(16),
        confirmed_at: Time.current  # skip email confirmation for SAML users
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
      saml_role = @auth.extra&.raw_info&.attributes&.dig('role')&.first
      return unless saml_role.present?

      # If custom roles exist (from F2 overlay), map SAML role to them
      if defined?(Overlay::CustomRole)
        custom_role = Overlay::CustomRole.find_by(account: @account, name: saml_role)
        account_user.update(custom_role: custom_role) if custom_role
      end
    end
  end

  class SamlProvisionError < StandardError; end
end
```

### Step 7: SamlMetadataParser

Parses IdP metadata XML so admins can upload a file instead of entering fields manually.

```ruby
# overlay/app/services/overlay/saml_metadata_parser.rb
module Overlay
  class SamlMetadataParser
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

### Step 8: SAML Callback Controller

```ruby
# overlay/app/controllers/overlay/saml_callbacks_controller.rb
module Overlay
  class SamlCallbacksController < Devise::OmniauthCallbacksController
    def saml
      account = find_account
      auth_hash = request.env['omniauth.auth']

      begin
        user, _account_user = Overlay::SamlUserBuilder.new(auth_hash, account).perform
        sign_in(user)
        redirect_to "/app/accounts/#{account.id}/dashboard"
      rescue Overlay::SamlProvisionError => e
        redirect_to '/app/login', alert: e.message
      rescue StandardError => e
        Rails.logger.error("SAML login failed: #{e.message}")
        redirect_to '/app/login', alert: 'SAML authentication failed'
      end
    end

    def failure
      redirect_to '/app/login', alert: 'SAML authentication failed'
    end

    private

    def find_account
      relay_state = params['RelayState']
      account_id = if relay_state.present?
                     JSON.parse(relay_state)['account_id'] rescue nil
                   else
                     session[:saml_account_id]
                   end
      Account.find(account_id)
    end
  end
end
```

### Step 9: SAML Initiation Controller

```ruby
# overlay/app/controllers/overlay/saml_sessions_controller.rb
module Overlay
  class SamlSessionsController < ApplicationController
    def new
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

### Step 10: SAML Settings Controller (admin CRUD)

```ruby
# overlay/app/controllers/api/v1/accounts/overlay/saml_settings_controller.rb
module Api::V1::Accounts::Overlay
  class SamlSettingsController < Api::V1::Accounts::BaseController
    before_action :authorize_request

    def show
      setting = Current.account.overlay_saml_setting
      if setting
        render json: setting_response(setting)
      else
        render json: { data: nil }
      end
    end

    def create
      setting = Current.account.build_overlay_saml_setting(saml_setting_params)
      setting.save!
      render json: setting_response(setting), status: :created
    end

    def update
      setting = Current.account.overlay_saml_setting
      setting.update!(saml_setting_params)
      render json: setting_response(setting)
    end

    def destroy
      Current.account.overlay_saml_setting&.destroy!
      head :ok
    end

    def upload_metadata
      xml = params[:file].read
      parsed = Overlay::SamlMetadataParser.new(xml).parse
      render json: { data: parsed }
    end

    def sp_metadata
      setting = Current.account.overlay_saml_setting
      # Return SP metadata XML for admin to upload to their IdP
      render xml: generate_sp_metadata(setting)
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

    # SECURITY: Never expose idp_cert in API responses
    def setting_response(setting)
      {
        data: setting.as_json(except: [:idp_cert]).merge(
          idp_cert_present: setting.idp_cert.present?
        )
      }
    end

    def generate_sp_metadata(setting)
      return '' unless setting

      <<~XML
        <?xml version="1.0" encoding="UTF-8"?>
        <md:EntityDescriptor xmlns:md="urn:oasis:names:tc:SAML:2.0:metadata"
          entityID="#{setting.sp_entity_id}">
          <md:SPSSODescriptor
            AuthnRequestsSigned="false"
            WantAssertionsSigned="true"
            protocolSupportEnumeration="urn:oasis:names:tc:SAML:2.0:protocol">
            <md:NameIDFormat>#{setting.name_identifier_format}</md:NameIDFormat>
            <md:AssertionConsumerService
              Binding="urn:oasis:names:tc:SAML:2.0:bindings:HTTP-POST"
              Location="#{setting.sp_entity_id}/auth/saml/callback"
              index="1"
              isDefault="true"/>
          </md:SPSSODescriptor>
        </md:EntityDescriptor>
      XML
    end
  end
end
```

### Step 11: Pundit Policy

```ruby
# overlay/app/policies/overlay/saml_setting_policy.rb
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

### Step 12: Routes

```ruby
# config/routes.rb — add:
# === COMMUNITY OVERLAY: SAML SSO (start) ===

# SAML callback (OmniAuth — IdP posts here)
devise_scope :user do
  post '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'
  get  '/auth/saml/callback', to: 'overlay/saml_callbacks#saml'  # some IdPs use GET
end

# SAML initiation (login button redirects here)
get '/auth/overlay_saml', to: 'overlay/saml_sessions#new'

# SAML settings API (admin CRUD)
namespace :api do
  namespace :v1 do
    resources :accounts, only: [] do
      scope module: :accounts do
        namespace :overlay do
          resource :saml_settings, only: [:show, :create, :update, :destroy] do
            post :upload_metadata
            get  :sp_metadata
          end
        end
      end
    end
  end
end
# === COMMUNITY OVERLAY: SAML SSO (end) ===
```

### Step 13: Vue — SSO Settings page

```
overlay/app/javascript/dashboard/components-next/overlay/sso/
  SamlSettingsPage.vue            -- main Settings > SSO page
  SamlConfigForm.vue              -- manual config form (entity ID, SSO URL, cert/fingerprint)
  SamlMetadataUpload.vue          -- drag-and-drop XML metadata file upload
  SamlTestButton.vue              -- "Test SSO" button (opens popup to verify SAML flow)
  SamlSpMetadataDownload.vue      -- "Download SP Metadata" button
  SamlAttributeMapping.vue        -- key-value editor: SAML attribute > Chatwoot field
  SsoLoginButton.vue              -- "Sign in with SSO" button on login page
  useSamlSettings.js              -- composable: CRUD + metadata upload
```

**SamlSettingsPage.vue behavior:**
- Toggle: "Enable SAML SSO" (master switch)
- Two config modes: "Upload IdP Metadata XML" (recommended) or "Manual Configuration"
- Manual fields: SP Entity ID (pre-filled with Chatwoot URL), IdP SSO URL, IdP Certificate (textarea) OR Certificate Fingerprint, Name ID Format dropdown, Default Role dropdown (agent/admin), Auto-provision toggle
- Attribute mapping editor: SAML attribute name > Chatwoot field (email, name, role)
- "Download SP Metadata" button for IdP configuration
- "Test SSO" button opens popup window to `/auth/overlay_saml?account_id=X`
- Save button

**SsoLoginButton.vue:**
- Renders on `/app/login` page when the account has SAML enabled
- Redirects to `/auth/overlay_saml?account_id=X`

**Pinia store:**
```
overlay/app/javascript/dashboard/store-next/overlay/samlSettings.js
```
State: `{ setting: null, loading: false, testResult: null }`
Actions: `fetchSettings(accountId)`, `saveSettings(accountId, payload)`, `uploadMetadata(accountId, file)`, `deleteSettings(accountId)`, `downloadSpMetadata(accountId)`

**Route registration:**
```javascript
// overlay/app/javascript/dashboard/routes/dashboard/settings/overlay/sso.routes.js
export default {
  path: 'overlay-sso',
  name: 'overlay_sso',
  meta: { permissions: ['administrator'] },
  component: () => import('../../../components-next/overlay/sso/SamlSettingsPage.vue'),
};
```

**Settings sidebar entry:**
```javascript
{
  icon: 'key',
  label: 'SINGLE_SIGN_ON',
  toState: 'overlay_sso',
  toStateName: 'overlay_sso',
  showOnlyToAdmins: true,
}
```

---

## Test matrix

Write ALL tests before or alongside implementation. Use OmniAuth test mode for SAML response mocking.

### Model specs

File: `spec/overlay/models/saml_setting_spec.rb`

| Test | Assertion |
|------|-----------|
| Valid setting with cert saves | `:valid?` is true |
| Valid setting with fingerprint saves | Cert blank but fingerprint present |
| Rejects when both cert and fingerprint blank | Validation error on base |
| Rejects invalid URL format | `idp_sso_target_url: 'not-a-url'` |
| One setting per account (uniqueness) | Second create raises uniqueness error |
| saml_options returns correct hash | All expected keys present |
| idp_cert is encrypted at rest | Read raw DB value, verify not plaintext |

### Service specs — SamlUserBuilder

File: `spec/overlay/services/saml_user_builder_spec.rb`

Set up OmniAuth test mode:
```ruby
OmniAuth.config.test_mode = true
# Build mock auth hash:
auth_hash = OmniAuth::AuthHash.new(
  provider: 'saml',
  uid: 'test@ops.example.org',
  info: { email: 'test@ops.example.org', name: 'Test User' },
  extra: { raw_info: { attributes: { 'role' => ['admin'] } } }
)
```

| Test | Assertion |
|------|-----------|
| Existing user logs in, no new user created | User.count unchanged |
| Existing user name updated from SAML | `user.reload.name` matches new name |
| New user created when auto_provision is true | User.count incremented |
| Login rejected when auto_provision is false and user not found | Raises `SamlProvisionError` |
| AccountUser created for existing user not in account | AccountUser.count incremented |
| Default role applied to new AccountUser | `account_user.role` matches default_role |
| SAML role attribute maps to custom role | Only if Overlay::CustomRole defined |
| Unknown SAML role name is ignored | No error, no role change |
| Email extracted from auth.info.email | Correct email used |
| Email falls back to auth.uid | When info.email is nil |
| **Email normalized to lowercase** | 'Test@ops.example.org' becomes 'test@ops.example.org' |

### Service specs — SamlMetadataParser

File: `spec/overlay/services/saml_metadata_parser_spec.rb`

| Test | Assertion |
|------|-----------|
| Parses Google Workspace metadata XML correctly | Returns SSO URL, cert |
| Extracts all expected fields | idp_sso_target_url, idp_cert, name_identifier_format |
| Handles metadata without SLO URL | idp_slo_target_url is nil |
| Rejects invalid XML gracefully | Raises descriptive error |

Use a fixture file with sample Google Workspace IdP metadata XML for these tests.

### Controller specs — SamlSettingsController

File: `spec/overlay/controllers/saml_settings_controller_spec.rb`

| Test | Assertion |
|------|-----------|
| Admin can create SAML settings | POST returns 201 |
| Admin can update SAML settings | PATCH returns 200 |
| Admin can delete SAML settings | DELETE returns 200 |
| Agent gets 403 | Unauthorized |
| Upload metadata parses XML and returns pre-filled values | POST upload_metadata returns parsed hash |
| SP metadata endpoint returns valid XML | GET sp_metadata returns XML content-type |
| **idp_cert is NOT in show response** | Response has `idp_cert_present: true` but no `idp_cert` key |

### Controller specs — SamlCallbacksController

File: `spec/overlay/controllers/saml_callbacks_controller_spec.rb`

Use OmniAuth test mode:
```ruby
OmniAuth.config.test_mode = true
OmniAuth.config.mock_auth[:saml] = OmniAuth::AuthHash.new(...)
```

| Test | Assertion |
|------|-----------|
| Valid SAML response signs in user and redirects to dashboard | Response redirects to `/app/accounts/X/dashboard` |
| Invalid SAML response redirects to login with error | Redirect to `/app/login` |
| SAML for disabled account redirects to login | Redirect with alert |
| Auto-provision disabled + unknown user redirects with error | Redirect with provision error message |

### Frontend specs (Vitest)

| File | Test |
|------|------|
| `SamlSettingsPage.spec.js` | Renders with enable toggle |
| `SamlConfigForm.spec.js` | Form validates required fields |
| `SamlMetadataUpload.spec.js` | File upload triggers parse API call |
| `SamlAttributeMapping.spec.js` | Key-value pairs editable |

---

## Edge cases to handle

1. **Email case sensitivity:** Normalize all emails to lowercase before User.find_by. SAML may return mixed-case email.
2. **RelayState preservation:** Some IdPs strip RelayState. Fall back to `session[:saml_account_id]` if RelayState is missing.
3. **Certificate rotation:** When IdP rotates cert, admin must update in Chatwoot. Surface clear error message on signature validation failure.
4. **Devise session vs token auth:** SAML callback must establish a session (not issue a token). Chatwoot uses `devise_token_auth` for API and session for dashboard. Verify `sign_in` creates a valid session.
5. **IdP cert NOT in API responses:** The `show` endpoint returns `idp_cert_present: true` instead of the actual cert.
6. **CSRF on callback:** SAML callback POST comes from IdP (cross-origin). OmniAuth handles CSRF exemption. Verify this.

## Security

- Certificate validation: always validate SAML response signatures. Never skip.
- `idp_cert` encrypted at rest via Rails 7 `encrypts`
- `idp_cert` never exposed in API responses
- Auto-provision risk: only people with valid IdP identities can create accounts. Safe for Self-Hosted Organization (single-tenant Google Workspace).
- Password login remains available as fallback (break-glass if IdP is down)
- SAML settings changes should be audited (if F1 audit log overlay is present)

## Manual testing (Mohan only — NOT automatable)

After all automated tests pass, Mohan must manually test:

1. Configure Google Workspace as IdP with SP metadata downloaded from Chatwoot
2. Click "Sign in with SSO" on login page — verify redirect to Google
3. Authenticate with Google Workspace — verify return to Chatwoot dashboard signed in
4. New user with auto_provision=true — verify user created and signed in
5. New user with auto_provision=false — verify login rejected
6. Existing user with changed name in IdP — verify name updated
7. Disable SSO — verify password login still works
8. Re-enable SSO — verify both login methods work

## Definition of done

- [ ] `omniauth-saml` and `devise-saml-authenticatable` gems in Gemfile
- [ ] Migration for `overlay_saml_settings` table
- [ ] `Overlay::SamlSetting` model with validations and `idp_cert` encryption
- [ ] `Overlay::SamlSettingsResolver` dynamically configures OmniAuth per account
- [ ] `Overlay::SamlUserBuilder` creates/updates users from SAML responses
- [ ] `Overlay::SamlMetadataParser` parses IdP metadata XML
- [ ] SAML callback controller handles sign-in and provisioning
- [ ] SAML initiation controller redirects to IdP
- [ ] SamlSettingsController with CRUD + metadata upload + SP metadata download
- [ ] SamlSettingPolicy — admin-only
- [ ] Routes in clearly-marked overlay block
- [ ] User model has `:omniauthable`
- [ ] Account model has `has_one :overlay_saml_setting`
- [ ] All model specs pass (validation, encryption, uniqueness)
- [ ] All service specs pass (user builder with OmniAuth mock, metadata parser)
- [ ] All controller specs pass (settings CRUD, callback sign-in, error handling)
- [ ] Vue SamlSettingsPage renders in Settings
- [ ] Vue SsoLoginButton renders on login page when SAML is enabled
- [ ] Vitest frontend specs pass
- [ ] Email normalization verified (case-insensitive lookup)
- [ ] IdP cert NOT exposed in API responses
- [ ] `OVERLAY.md` entry written
- [ ] **BLOCKED until Mohan completes manual Google Workspace SAML test (8 items above)**
