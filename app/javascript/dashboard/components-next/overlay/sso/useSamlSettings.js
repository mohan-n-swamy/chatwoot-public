import { computed } from 'vue';
import { useSamlSettingsStore } from '../../../store-next/overlay/samlSettings';

/**
 * Composable for SAML settings CRUD + metadata upload.
 * Wraps the Pinia store with a cleaner API for components.
 */
export function useSamlSettings(accountId) {
  const store = useSamlSettingsStore();

  const setting = computed(() => store.setting);
  const loading = computed(() => store.loading);
  const isConfigured = computed(() => !!store.setting);
  const isEnabled = computed(() => store.setting?.enabled ?? false);

  async function fetchSettings() {
    return store.fetchSettings(accountId);
  }

  async function saveSettings(payload) {
    return store.saveSettings(accountId, payload);
  }

  async function uploadMetadata(file) {
    return store.uploadMetadata(accountId, file);
  }

  async function deleteSettings() {
    return store.deleteSettings(accountId);
  }

  async function downloadSpMetadata() {
    const xml = await store.downloadSpMetadata(accountId);
    // Trigger browser download
    const blob = new Blob([xml], { type: 'application/xml' });
    const url = URL.createObjectURL(blob);
    const a = document.createElement('a');
    a.href = url;
    a.download = 'sp-metadata.xml';
    a.click();
    URL.revokeObjectURL(url);
    return xml;
  }

  function testSso() {
    const testUrl = `/auth/overlay_saml?account_id=${accountId}`;
    window.open(testUrl, 'sso_test', 'width=600,height=700');
  }

  return {
    setting,
    loading,
    isConfigured,
    isEnabled,
    fetchSettings,
    saveSettings,
    uploadMetadata,
    deleteSettings,
    downloadSpMetadata,
    testSso,
  };
}
