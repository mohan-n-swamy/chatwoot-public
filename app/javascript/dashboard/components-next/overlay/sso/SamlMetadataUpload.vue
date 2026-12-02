<template>
  <div
    class="rounded-lg border-2 border-dashed border-slate-300 bg-slate-50 p-6 text-center"
    :class="{ 'border-blue-400 bg-blue-50': isDragging }"
    @dragover.prevent="isDragging = true"
    @dragleave="isDragging = false"
    @drop.prevent="handleDrop"
  >
    <div class="flex flex-col items-center gap-2">
      <svg
        class="h-8 w-8 text-slate-400"
        fill="none"
        viewBox="0 0 24 24"
        stroke="currentColor"
      >
        <path
          stroke-linecap="round"
          stroke-linejoin="round"
          stroke-width="2"
          d="M7 16a4 4 0 01-.88-7.903A5 5 0 1115.9 6L16 6a5 5 0 011 9.9M15 13l-3-3m0 0l-3 3m3-3v12"
        />
      </svg>
      <p class="text-sm text-slate-600">
        Drop your IdP metadata XML file here, or
        <label class="cursor-pointer text-blue-600 hover:underline">
          browse
          <input
            type="file"
            accept=".xml,text/xml,application/xml"
            class="hidden"
            @change="handleFileSelect"
          />
        </label>
      </p>
      <p class="text-xs text-slate-400">
        Download the metadata XML from your identity provider (e.g., Google Workspace Admin > Apps > SAML Apps).
      </p>
    </div>

    <div
      v-if="error"
      class="mt-3 rounded-md bg-red-50 p-2 text-sm text-red-600"
    >
      {{ error }}
    </div>

    <div
      v-if="parsing"
      class="mt-3 text-sm text-blue-600"
    >
      Parsing metadata...
    </div>
  </div>
</template>

<script setup>
import { ref } from 'vue';
import { useRoute } from 'vue-router';
import { useSamlSettings } from './useSamlSettings';

const emit = defineEmits(['parsed']);
const route = useRoute();
const { uploadMetadata } = useSamlSettings(route.params.accountId);

const isDragging = ref(false);
const error = ref(null);
const parsing = ref(false);

async function processFile(file) {
  if (!file) return;

  if (!file.name.endsWith('.xml') && file.type !== 'text/xml' && file.type !== 'application/xml') {
    error.value = 'Please upload an XML file.';
    return;
  }

  error.value = null;
  parsing.value = true;

  try {
    const parsed = await uploadMetadata(file);
    emit('parsed', parsed);
  } catch (e) {
    error.value = e.response?.data?.message || 'Failed to parse metadata file.';
  } finally {
    parsing.value = false;
  }
}

function handleDrop(event) {
  isDragging.value = false;
  const file = event.dataTransfer.files[0];
  processFile(file);
}

function handleFileSelect(event) {
  const file = event.target.files[0];
  processFile(file);
}
</script>
