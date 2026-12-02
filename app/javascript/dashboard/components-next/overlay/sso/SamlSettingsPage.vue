<template>
  <div class="flex flex-col gap-6 p-6">
    <div class="flex items-center justify-between">
      <div>
        <h2 class="text-lg font-semibold text-slate-900">
          Single Sign-On (SAML)
        </h2>
        <p class="mt-1 text-sm text-slate-500">
          Configure SAML SSO to allow agents to log in via your identity provider.
        </p>
      </div>
    </div>

    <div v-if="loading" class="flex items-center justify-center py-12">
      <span class="text-sm text-slate-400">Loading SSO settings...</span>
    </div>

    <template v-else>
      <!-- Enable toggle -->
      <div class="flex items-center gap-3 rounded-lg border border-slate-200 bg-white p-4">
        <label class="flex cursor-pointer items-center gap-3">
          <input
            type="checkbox"
            :checked="form.enabled"
            class="h-4 w-4 rounded border-slate-300 text-blue-600"
            @change="form.enabled = $event.target.checked"
          />
          <span class="text-sm font-medium text-slate-700">
            Enable SAML SSO
          </span>
        </label>
      </div>

      <!-- Config mode tabs -->
      <div class="flex gap-2">
        <button
          :class="[
            'rounded-md px-3 py-1.5 text-sm font-medium',
            configMode === 'upload'
              ? 'bg-blue-50 text-blue-700'
              : 'text-slate-500 hover:text-slate-700',
          ]"
          @click="configMode = 'upload'"
        >
          Upload IdP Metadata XML
        </button>
        <button
          :class="[
            'rounded-md px-3 py-1.5 text-sm font-medium',
            configMode === 'manual'
              ? 'bg-blue-50 text-blue-700'
              : 'text-slate-500 hover:text-slate-700',
          ]"
          @click="configMode = 'manual'"
        >
          Manual Configuration
        </button>
      </div>

      <!-- Upload mode -->
      <SamlMetadataUpload
        v-if="configMode === 'upload'"
        @parsed="applyParsedMetadata"
      />

      <!-- Manual config form -->
      <SamlConfigForm
        v-if="configMode === 'manual'"
        v-model="form"
      />

      <!-- Attribute mapping -->
      <SamlAttributeMapping v-model="form.attribute_statements" />

      <!-- Actions row -->
      <div class="flex items-center gap-3">
        <button
          class="rounded-md bg-blue-600 px-4 py-2 text-sm font-medium text-white hover:bg-blue-700 disabled:opacity-50"
          :disabled="loading"
          @click="handleSave"
        >
          Save Settings
        </button>

        <SamlTestButton v-if="isConfigured" />

        <SamlSpMetadataDownload v-if="isConfigured" />

        <button
          v-if="isConfigured"
          class="rounded-md border border-red-300 px-4 py-2 text-sm font-medium text-red-600 hover:bg-red-50"
          @click="handleDelete"
        >
          Remove SSO Configuration
        </button>
      </div>

      <!-- Status -->
      <div
        v-if="saveStatus"
        :class="[
          'rounded-md p-3 text-sm',
          saveStatus === 'success'
            ? 'bg-green-50 text-green-700'
            : 'bg-red-50 text-red-700',
        ]"
      >
        {{ saveMessage }}
      </div>
    </template>
  </div>
</template>

<script setup>
import { ref, reactive, onMounted, computed } from 'vue';
import { useRoute } from 'vue-router';
import { useSamlSettings } from './useSamlSettings';
import SamlConfigForm from './SamlConfigForm.vue';
import SamlMetadataUpload from './SamlMetadataUpload.vue';
import SamlTestButton from './SamlTestButton.vue';
import SamlSpMetadataDownload from './SamlSpMetadataDownload.vue';
import SamlAttributeMapping from './SamlAttributeMapping.vue';

const route = useRoute();
const accountId = computed(() => route.params.accountId);

const {
  setting,
  loading,
  isConfigured,
  fetchSettings,
  saveSettings,
  deleteSettings,
} = useSamlSettings(accountId.value);

const configMode = ref('upload');
const saveStatus = ref(null);
const saveMessage = ref('');

const form = reactive({
  sp_entity_id: '',
  idp_sso_target_url: '',
  idp_slo_target_url: '',
  idp_cert: '',
  idp_cert_fingerprint: '',
  name_identifier_format:
    'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress',
  sso_default_role: 'agent',
  auto_provision: true,
  enabled: false,
  attribute_statements: {},
});

onMounted(async () => {
  await fetchSettings();
  if (setting.value) {
    Object.assign(form, setting.value);
    // idp_cert is not in the response — don't overwrite
    form.idp_cert = '';
    configMode.value = 'manual';
  } else {
    // Pre-fill SP entity ID with current domain
    form.sp_entity_id = window.location.origin;
  }
});

function applyParsedMetadata(parsed) {
  form.idp_sso_target_url = parsed.idp_sso_target_url || '';
  form.idp_slo_target_url = parsed.idp_slo_target_url || '';
  form.idp_cert = parsed.idp_cert || '';
  form.idp_cert_fingerprint = parsed.idp_cert_fingerprint || '';
  form.name_identifier_format =
    parsed.name_identifier_format || form.name_identifier_format;
  configMode.value = 'manual';
}

async function handleSave() {
  try {
    saveStatus.value = null;
    const payload = { ...form };
    // Don't send empty cert (would clear existing encrypted value)
    if (!payload.idp_cert) {
      delete payload.idp_cert;
    }
    await saveSettings(payload);
    saveStatus.value = 'success';
    saveMessage.value = 'SAML settings saved successfully.';
  } catch (error) {
    saveStatus.value = 'error';
    saveMessage.value =
      error.response?.data?.message || 'Failed to save SAML settings.';
  }
}

async function handleDelete() {
  if (!confirm('Remove SSO configuration? Agents will need to use password login.')) {
    return;
  }
  try {
    await deleteSettings();
    Object.assign(form, {
      sp_entity_id: window.location.origin,
      idp_sso_target_url: '',
      idp_slo_target_url: '',
      idp_cert: '',
      idp_cert_fingerprint: '',
      name_identifier_format:
        'urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress',
      sso_default_role: 'agent',
      auto_provision: true,
      enabled: false,
      attribute_statements: {},
    });
    saveStatus.value = 'success';
    saveMessage.value = 'SSO configuration removed.';
  } catch (error) {
    saveStatus.value = 'error';
    saveMessage.value = 'Failed to remove SSO configuration.';
  }
}
</script>
