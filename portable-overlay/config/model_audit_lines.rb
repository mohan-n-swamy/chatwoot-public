# frozen_string_literal: true

# === COMMUNITY OVERLAY: Audit Log — Model Macros ===
# These are the SINGLE LINES to add inside each model class body.
# They are listed here for reference. Each line goes into the corresponding
# model file in the Chatwoot fork (app/models/*.rb).
# Do NOT change any other code in the model files.

# app/models/account.rb
# audited only: [:name, :locale, :domain, :support_email, :auto_resolve_duration, :limits]

# app/models/user.rb
# audited only: [:name, :email, :type], except: [:password_digest, :encrypted_password, :tokens, :sign_in_count, :current_sign_in_at, :last_sign_in_at]

# app/models/account_user.rb
# audited only: [:role, :availability, :auto_offline], associated_with: :account

# app/models/inbox.rb
# audited only: [:name, :enable_auto_assignment, :auto_assignment_config, :greeting_enabled, :greeting_message, :working_hours_enabled, :timezone, :csat_survey_enabled], associated_with: :account

# app/models/inbox_member.rb
# audited associated_with: :inbox

# app/models/team.rb
# audited only: [:name, :description, :allow_auto_assign], associated_with: :account

# app/models/team_member.rb
# audited associated_with: :team

# app/models/macro.rb
# audited only: [:name, :actions, :visibility], associated_with: :account

# app/models/automation_rule.rb
# audited only: [:name, :description, :event_name, :conditions, :actions, :active], associated_with: :account

# app/models/agent_bot.rb
# audited only: [:name, :description, :outgoing_url], associated_with: :account

# app/models/webhook.rb
# audited only: [:url, :subscriptions], associated_with: :account

# app/models/canned_response.rb
# audited only: [:short_code, :content], associated_with: :account

# app/models/custom_attribute_definition.rb
# audited only: [:attribute_display_name, :attribute_display_type, :attribute_key, :attribute_model], associated_with: :account
