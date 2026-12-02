# DOCTRINE Baseline — Inherited / Upstream Exceptions

Recorded on 2026-12-01 during clean-room open-source generalization (`oss-publish`).
All secrets/credentials were verified clean via `gitleaks detect --no-git` and `leak-gate.py`.
Remaining static `doctrine-check.sh` hits below come from inherited upstream test fixtures or legacy migration schemas:

```text
WARN   E4     naive timestamp column (prefer timestamptz):
         tools/ci/specs/data-migration.md:135:- Log every retry with timestamp, URL, attempt number.
         tools/ci/specs/data-migration.md:144:4. Log: timestamp, endpoint, page number, HTTP status, record count per page.
BLOCK  E13    possible hardcoded credential:
         chatwoot-bot/tests/integration/test_webhook_handler.py:38:HMAC_SECRET = "test-secret-key-12345"
         lib/redis/redis_keys.rb:37:  USER_SSO_AUTH_TOKEN = 'USER_SSO_AUTH_TOKEN::%<user_id>d::%<token>s'.freeze
         app/javascript/widget/api/specs/endPoints.spec.js:103:    const websiteToken = 'ADSDJ2323MSDSDFMMMASDM';
         spec/services/tiktok/token_service_spec.rb:7:      access_token: 'old-access-token',
         spec/services/tiktok/token_service_spec.rb:8:      refresh_token: 'old-refresh-token',
         spec/services/tiktok/token_service_spec.rb:31:          access_token: 'new-access-token',
         spec/services/tiktok/token_service_spec.rb:32:          refresh_token: 'new-refresh-token',
         app/javascript/widget/helpers/specs/urlParamsHelper.spec.js:44:        websiteToken: 'random-website-token',
         spec/jobs/webhooks/instagram_events_job_spec.rb:228:        instagram_channel.update(access_token: 'valid_instagram_token')
         spec/controllers/linear/callbacks_controller_spec.rb:135:          access_token: 'existing_access_token',
         spec/controllers/tiktok/callbacks_controller_spec.rb:81:      access_token: 'old-access-token',
         spec/controllers/tiktok/callbacks_controller_spec.rb:82:      refresh_token: 'old-refresh-token',
         spec/builders/messages/instagram/message_builder_spec.rb:23:      instagram_channel.update(access_token: 'valid_instagram_token')
         spec/controllers/api/v1/accounts/tiktok/authorizations_controller_spec.rb:25:        with_modified_env TIKTOK_APP_ID: 'tiktok-app-id', TIKTOK_APP_SECRET: 'tiktok-app-secret' do
         spec/controllers/api/v1/accounts/tiktok/authorizations_controller_spec.rb:36:          with_modified_env TIKTOK_APP_ID: 'tiktok-app-id', TIKTOK_APP_SECRET: 'tiktok-app-secret' do
         spec/controllers/webhooks/instagram_controller_spec.rb:60:      facebook_secret = 'test-facebook-secret'
         spec/controllers/webhooks/whatsapp_controller_spec.rb:61:      channel_secret = 'channel-whatsapp-secret'
         spec/lib/integrations/linear/access_token_service_spec.rb:21:          access_token: 'valid_access_token',
         spec
```
