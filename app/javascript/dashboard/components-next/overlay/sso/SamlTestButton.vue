<template>
  <button
    class="rounded-md border border-slate-300 px-4 py-2 text-sm font-medium text-slate-700 hover:bg-slate-50"
    @click="handleTest"
  >
    Test SSO
  </button>
</template>

<script setup>
import { computed } from 'vue';
import { useRoute } from 'vue-router';

const route = useRoute();
const accountId = computed(() => route.params.accountId);

function handleTest() {
  const testUrl = `/auth/overlay_saml?account_id=${accountId.value}`;
  window.open(testUrl, 'sso_test', 'width=600,height=700');
}
</script>
