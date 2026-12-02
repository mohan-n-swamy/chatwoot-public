<template>
  <button
    class="rounded-md border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50 disabled:opacity-50"
    :disabled="downloading"
    @click="handleDownload"
  >
    {{ downloading ? 'Downloading...' : 'Download SP Metadata' }}
  </button>
</template>

<script setup>
import { ref } from 'vue';
import { useRoute } from 'vue-router';
import { useSamlSettings } from './useSamlSettings';

const route = useRoute();
const { downloadSpMetadata } = useSamlSettings(route.params.accountId);
const downloading = ref(false);

async function handleDownload() {
  downloading.value = true;
  try {
    await downloadSpMetadata();
  } catch (e) {
    // eslint-disable-next-line no-console
    console.error('Failed to download SP metadata:', e);
  } finally {
    downloading.value = false;
  }
}
</script>
