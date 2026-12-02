<template>
  <a
    v-if="ssoEnabled"
    :href="ssoUrl"
    class="flex w-full items-center justify-center gap-2 rounded-md border border-slate-300 bg-white px-4 py-2 text-sm font-medium text-slate-700 shadow-sm hover:bg-slate-50"
  >
    <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
      <path
        stroke-linecap="round"
        stroke-linejoin="round"
        stroke-width="2"
        d="M15 7a2 2 0 012 2m4 0a6 6 0 01-7.743 5.743L11 17H9v2H7v2H4a1 1 0 01-1-1v-2.586a1 1 0 01.293-.707l5.964-5.964A6 6 0 1121 9z"
      />
    </svg>
    Sign in with SSO
  </a>
</template>

<script setup>
import { computed } from 'vue';

const props = defineProps({
  accountId: {
    type: [Number, String],
    required: true,
  },
  ssoEnabled: {
    type: Boolean,
    default: false,
  },
});

const ssoUrl = computed(
  () => `/auth/overlay_saml?account_id=${props.accountId}`
);
</script>
