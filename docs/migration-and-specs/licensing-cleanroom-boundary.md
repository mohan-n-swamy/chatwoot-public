# Chatwoot Licensing and Community vs Enterprise Split

## MIT License (core)

Copyright (c) 2017-2024 Chatwoot Inc.

Portions of this software are licensed as follows:

* All content that resides under the "enterprise/" directory of this repository, if that directory exists, is licensed under the license defined in "enterprise/LICENSE".
* All third party components incorporated into the Chatwoot Software are licensed under the original license provided by the owner of the applicable component.
* Content outside of the above mentioned directories or restrictions above is available under the "MIT Expat" license as defined below.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in
all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN
THE SOFTWARE.


## Enterprise License (enterprise/)

The Chatwoot Enterprise license (the “Enterprise License”)
Copyright (c) 2017-2025 Chatwoot Inc

With regard to the Chatwoot Software:

This software and associated documentation files (the "Software") may only be
used in production, if you (and any entity that you represent) have agreed to,
and are in compliance with, the Chatwoot Subscription Terms of Service, available
at https://www.chatwoot.com/terms-of-service/ (the “Enterprise Terms”), or other
agreement governing the use of the Software, as agreed by you and Chatwoot,
and otherwise have a valid Chatwoot Enterprise License for the
correct number of user seats. Subject to the foregoing sentence, you are free to
modify this Software and publish patches to the Software. You agree that Chatwoot
and/or its licensors (as applicable) retain all right, title and interest in and
to all such modifications and/or patches, and all such modifications and/or
patches may only be used, copied, modified, displayed, distributed, or otherwise
exploited with a valid Chatwoot Enterprise subscription for the correct
number of user seats. Notwithstanding the foregoing, you may copy and modify
the Software for development and testing purposes, without requiring a
subscription. You agree that Chatwoot and/or its licensors (as applicable) retain
all right, title and interest in and to all such modifications. You are not
granted any other rights beyond what is expressly stated herein. Subject to the
foregoing, it is forbidden to copy, merge, publish, distribute, sublicense,
and/or sell the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.

For all third party components incorporated into the Chatwoot Software, those
components are licensed under the original license provided by the owner of the
applicable component.


## Enterprise-only models (features locked behind paid license)

enterprise/app/models/account_saml_settings.rb
enterprise/app/models/agent_capacity_policy.rb
enterprise/app/models/applied_sla.rb
enterprise/app/models/article_embedding.rb
enterprise/app/models/captain_inbox.rb
enterprise/app/models/captain/assistant_response.rb
enterprise/app/models/captain/assistant.rb
enterprise/app/models/captain/custom_tool.rb
enterprise/app/models/captain/document.rb
enterprise/app/models/captain/scenario.rb
enterprise/app/models/channel/voice.rb
enterprise/app/models/company.rb
enterprise/app/models/concerns/agentable.rb
enterprise/app/models/concerns/captain_tools_helpers.rb
enterprise/app/models/concerns/safe_endpoint_validatable.rb
enterprise/app/models/concerns/toolable.rb
enterprise/app/models/copilot_message.rb
enterprise/app/models/copilot_thread.rb
enterprise/app/models/custom_role.rb
enterprise/app/models/enterprise/account_user.rb
enterprise/app/models/enterprise/account.rb
enterprise/app/models/enterprise/account/plan_usage_and_limits.rb
enterprise/app/models/enterprise/activity_message_handler.rb
enterprise/app/models/enterprise/application_record.rb
enterprise/app/models/enterprise/audit_log.rb
enterprise/app/models/enterprise/audit/account_user.rb
enterprise/app/models/enterprise/audit/account.rb
enterprise/app/models/enterprise/audit/agent_bot.rb
enterprise/app/models/enterprise/audit/automation_rule.rb
enterprise/app/models/enterprise/audit/conversation.rb
enterprise/app/models/enterprise/audit/inbox_member.rb
enterprise/app/models/enterprise/audit/inbox.rb
enterprise/app/models/enterprise/audit/macro.rb
enterprise/app/models/enterprise/audit/team_member.rb
enterprise/app/models/enterprise/audit/team.rb
enterprise/app/models/enterprise/audit/user.rb
enterprise/app/models/enterprise/audit/webhook.rb
enterprise/app/models/enterprise/automation_rule.rb
enterprise/app/models/enterprise/channelable.rb
enterprise/app/models/enterprise/concerns/account_user.rb
enterprise/app/models/enterprise/concerns/account.rb
enterprise/app/models/enterprise/concerns/article.rb
enterprise/app/models/enterprise/concerns/assignment_policy.rb
enterprise/app/models/enterprise/concerns/attachment.rb
enterprise/app/models/enterprise/concerns/contact.rb
enterprise/app/models/enterprise/concerns/conversation.rb
enterprise/app/models/enterprise/concerns/custom_attribute_definition.rb
enterprise/app/models/enterprise/concerns/inbox.rb
enterprise/app/models/enterprise/concerns/portal.rb
enterprise/app/models/enterprise/concerns/user.rb
enterprise/app/models/enterprise/conversation.rb
enterprise/app/models/enterprise/inbox_agent_availability.rb
enterprise/app/models/enterprise/inbox.rb
enterprise/app/models/enterprise/message.rb
enterprise/app/models/inbox_capacity_limit.rb
enterprise/app/models/sla_event.rb
enterprise/app/models/sla_policy.rb


## Enterprise-only controllers

enterprise/app/controllers/api/v1/accounts/agent_capacity_policies_controller.rb
enterprise/app/controllers/api/v1/accounts/agent_capacity_policies/inbox_limits_controller.rb
enterprise/app/controllers/api/v1/accounts/agent_capacity_policies/users_controller.rb
enterprise/app/controllers/api/v1/accounts/applied_slas_controller.rb
enterprise/app/controllers/api/v1/accounts/audit_logs_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/assistant_responses_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/assistants_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/bulk_actions_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/copilot_messages_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/copilot_threads_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/custom_tools_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/documents_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/inboxes_controller.rb
enterprise/app/controllers/api/v1/accounts/captain/scenarios_controller.rb
enterprise/app/controllers/api/v1/accounts/companies_controller.rb
enterprise/app/controllers/api/v1/accounts/conference_controller.rb
enterprise/app/controllers/api/v1/accounts/contacts/calls_controller.rb
enterprise/app/controllers/api/v1/accounts/custom_roles_controller.rb
enterprise/app/controllers/api/v1/accounts/enterprise_accounts_controller.rb
enterprise/app/controllers/api/v1/accounts/reporting_events_controller.rb
enterprise/app/controllers/api/v1/accounts/saml_settings_controller.rb
enterprise/app/controllers/api/v1/accounts/sla_policies_controller.rb
enterprise/app/controllers/api/v1/auth_controller.rb
enterprise/app/controllers/custom_domains_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts_settings.rb
enterprise/app/controllers/enterprise/api/v1/accounts/agents_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts/conversations_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts/csat_survey_responses_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts/inboxes_controller.rb
enterprise/app/controllers/enterprise/api/v1/accounts/portals_controller.rb
enterprise/app/controllers/enterprise/api/v2/accounts_controller.rb
enterprise/app/controllers/enterprise/concerns/application_controller_concern.rb
enterprise/app/controllers/enterprise/devise_overrides/omniauth_callbacks_controller.rb
enterprise/app/controllers/enterprise/devise_overrides/passwords_controller.rb
enterprise/app/controllers/enterprise/devise_overrides/sessions_controller.rb
enterprise/app/controllers/enterprise/public/api/v1/portals/articles_controller.rb
enterprise/app/controllers/enterprise/super_admin/accounts_controller.rb
enterprise/app/controllers/enterprise/super_admin/app_configs_controller.rb
enterprise/app/controllers/enterprise/webhooks/firecrawl_controller.rb
enterprise/app/controllers/enterprise/webhooks/stripe_controller.rb
enterprise/app/controllers/enterprise/widgets_controller.rb
enterprise/app/controllers/super_admin/enterprise_base_controller.rb
enterprise/app/controllers/super_admin/response_documents_controller.rb
enterprise/app/controllers/super_admin/responses_controller.rb
enterprise/app/controllers/twilio/voice_controller.rb


## Enterprise-only services

enterprise/app/services/captain/assistant/agent_runner_service.rb
enterprise/app/services/captain/assistant/runner_callbacks_helper.rb
enterprise/app/services/captain/assistant/trace_payload_helper.rb
enterprise/app/services/captain/copilot/chat_service.rb
enterprise/app/services/captain/llm/assistant_chat_service.rb
enterprise/app/services/captain/llm/contact_attributes_service.rb
enterprise/app/services/captain/llm/contact_notes_service.rb
enterprise/app/services/captain/llm/conversation_faq_service.rb
enterprise/app/services/captain/llm/embedding_service.rb
enterprise/app/services/captain/llm/faq_generator_service.rb
enterprise/app/services/captain/llm/paginated_faq_generator_service.rb
enterprise/app/services/captain/llm/pdf_processing_service.rb
enterprise/app/services/captain/llm/system_prompts_service.rb
enterprise/app/services/captain/llm/translate_query_service.rb
enterprise/app/services/captain/onboarding/website_analyzer_service.rb
enterprise/app/services/captain/open_ai_message_builder_service.rb
enterprise/app/services/captain/tool_registry_service.rb
enterprise/app/services/captain/tools/base_service.rb
enterprise/app/services/captain/tools/base_tool.rb
enterprise/app/services/captain/tools/copilot/get_article_service.rb
enterprise/app/services/captain/tools/copilot/get_contact_service.rb
enterprise/app/services/captain/tools/copilot/get_conversation_service.rb
enterprise/app/services/captain/tools/copilot/search_articles_service.rb
enterprise/app/services/captain/tools/copilot/search_contacts_service.rb
enterprise/app/services/captain/tools/copilot/search_conversations_service.rb
enterprise/app/services/captain/tools/copilot/search_linear_issues_service.rb
enterprise/app/services/captain/tools/custom_http_tool.rb
enterprise/app/services/captain/tools/firecrawl_service.rb
enterprise/app/services/captain/tools/instrumentation.rb
enterprise/app/services/captain/tools/search_documentation_service.rb
enterprise/app/services/captain/tools/search_reply_documentation_service.rb
enterprise/app/services/captain/tools/simple_page_crawl_service.rb
enterprise/app/services/cloudflare/base_cloudflare_zone_service.rb
enterprise/app/services/cloudflare/check_custom_hostname_service.rb
enterprise/app/services/cloudflare/create_custom_hostname_service.rb
enterprise/app/services/companies/business_email_detector_service.rb
enterprise/app/services/contacts/company_association_service.rb
enterprise/app/services/enterprise/action_service.rb
enterprise/app/services/enterprise/auto_assignment/assignment_service.rb
enterprise/app/services/enterprise/auto_assignment/balanced_selector.rb
enterprise/app/services/enterprise/auto_assignment/capacity_service.rb
enterprise/app/services/enterprise/billing/cancel_cloud_subscriptions_service.rb
enterprise/app/services/enterprise/billing/create_session_service.rb
enterprise/app/services/enterprise/billing/create_stripe_customer_service.rb
enterprise/app/services/enterprise/billing/handle_stripe_event_service.rb
enterprise/app/services/enterprise/billing/reconcile_plan_features_service.rb
enterprise/app/services/enterprise/billing/topup_checkout_service.rb
enterprise/app/services/enterprise/billing/topup_fulfillment_service.rb
enterprise/app/services/enterprise/clearbit_lookup_service.rb
enterprise/app/services/enterprise/contacts/contactable_inboxes_service.rb
enterprise/app/services/enterprise/conversations/permission_filter_service.rb
enterprise/app/services/enterprise/message_templates/hook_execution_service.rb
enterprise/app/services/enterprise/search_service.rb
enterprise/app/services/enterprise/website_branding_service.rb
enterprise/app/services/internal/account_analysis/account_updater_service.rb
enterprise/app/services/internal/account_analysis/content_evaluator_service.rb
enterprise/app/services/internal/account_analysis/discord_notifier_service.rb
enterprise/app/services/internal/account_analysis/prompts_service.rb
enterprise/app/services/internal/account_analysis/threat_analyser_service.rb
enterprise/app/services/internal/account_analysis/website_scraper_service.rb
enterprise/app/services/internal/accounts/internal_attributes_service.rb
enterprise/app/services/internal/reconcile_plan_config_service.rb
enterprise/app/services/llm/base_ai_service.rb
enterprise/app/services/llm/legacy_base_open_ai_service.rb
enterprise/app/services/messages/audio_transcription_service.rb
enterprise/app/services/messages/reindex_service.rb
enterprise/app/services/page_crawler_service.rb
enterprise/app/services/sla/evaluate_applied_sla_service.rb
enterprise/app/services/twilio/voice_webhook_setup_service.rb
enterprise/app/services/voice/call_message_builder.rb
enterprise/app/services/voice/call_session_sync_service.rb
enterprise/app/services/voice/call_status/manager.rb
enterprise/app/services/voice/conference/manager.rb
enterprise/app/services/voice/conference/name.rb
enterprise/app/services/voice/inbound_call_builder.rb
enterprise/app/services/voice/outbound_call_builder.rb
enterprise/app/services/voice/provider/twilio/adapter.rb
enterprise/app/services/voice/provider/twilio/conference_service.rb
enterprise/app/services/voice/provider/twilio/token_service.rb
enterprise/app/services/voice/status_update_service.rb
