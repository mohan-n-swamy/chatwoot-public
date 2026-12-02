<template>
  <div class="space-y-4 rounded-lg border border-slate-200 bg-white p-4">
    <h3 class="text-sm font-semibold text-slate-700">SAML Configuration</h3>

    <!-- SP Entity ID -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        SP Entity ID (Audience URI)
      </label>
      <input
        type="text"
        :value="modelValue.sp_entity_id"
        class="mt-1 block w-full rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        placeholder="https://chatwoot.ops.example.org"
        @input="emit('update:modelValue', { ...modelValue, sp_entity_id: $event.target.value })"
      />
      <p class="mt-1 text-xs text-slate-400">
        Your Chatwoot instance URL. Used as the SAML Service Provider identifier.
      </p>
    </div>

    <!-- IdP SSO URL -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        IdP SSO URL *
      </label>
      <input
        type="url"
        :value="modelValue.idp_sso_target_url"
        class="mt-1 block w-full rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        placeholder="https://accounts.google.com/o/saml2/idp?idpid=..."
        required
        @input="emit('update:modelValue', { ...modelValue, idp_sso_target_url: $event.target.value })"
      />
    </div>

    <!-- IdP SLO URL (optional) -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        IdP SLO URL (optional)
      </label>
      <input
        type="url"
        :value="modelValue.idp_slo_target_url"
        class="mt-1 block w-full rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        placeholder="https://accounts.google.com/o/saml2/slo?..."
        @input="emit('update:modelValue', { ...modelValue, idp_slo_target_url: $event.target.value })"
      />
    </div>

    <!-- IdP Certificate -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        IdP Certificate
      </label>
      <textarea
        :value="modelValue.idp_cert"
        class="mt-1 block w-full rounded-md border-slate-300 font-mono text-xs shadow-sm focus:border-blue-500 focus:ring-blue-500"
        rows="4"
        placeholder="-----BEGIN CERTIFICATE-----&#10;...&#10;-----END CERTIFICATE-----"
        @input="emit('update:modelValue', { ...modelValue, idp_cert: $event.target.value })"
      />
      <p class="mt-1 text-xs text-slate-400">
        Paste the X.509 certificate from your IdP. Either this or the fingerprint is required.
      </p>
    </div>

    <!-- Certificate Fingerprint (alternative) -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        Certificate Fingerprint (alternative)
      </label>
      <input
        type="text"
        :value="modelValue.idp_cert_fingerprint"
        class="mt-1 block w-full rounded-md border-slate-300 font-mono text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        placeholder="AB:CD:EF:01:23:45:..."
        @input="emit('update:modelValue', { ...modelValue, idp_cert_fingerprint: $event.target.value })"
      />
    </div>

    <!-- Name ID Format -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        Name ID Format
      </label>
      <select
        :value="modelValue.name_identifier_format"
        class="mt-1 block w-full rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        @change="emit('update:modelValue', { ...modelValue, name_identifier_format: $event.target.value })"
      >
        <option value="urn:oasis:names:tc:SAML:1.1:nameid-format:emailAddress">
          Email Address
        </option>
        <option value="urn:oasis:names:tc:SAML:2.0:nameid-format:persistent">
          Persistent
        </option>
        <option value="urn:oasis:names:tc:SAML:2.0:nameid-format:transient">
          Transient
        </option>
        <option value="urn:oasis:names:tc:SAML:1.1:nameid-format:unspecified">
          Unspecified
        </option>
      </select>
    </div>

    <!-- Default Role -->
    <div>
      <label class="block text-xs font-medium text-slate-600">
        Default Role for New Users
      </label>
      <select
        :value="modelValue.sso_default_role"
        class="mt-1 block w-full rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
        @change="emit('update:modelValue', { ...modelValue, sso_default_role: $event.target.value })"
      >
        <option value="agent">Agent</option>
        <option value="admin">Administrator</option>
      </select>
    </div>

    <!-- Auto-provision toggle -->
    <div class="flex items-center gap-3">
      <label class="flex cursor-pointer items-center gap-2">
        <input
          type="checkbox"
          :checked="modelValue.auto_provision"
          class="h-4 w-4 rounded border-slate-300 text-blue-600"
          @change="emit('update:modelValue', { ...modelValue, auto_provision: $event.target.checked })"
        />
        <span class="text-sm text-slate-700">
          Auto-provision new users on first SAML login
        </span>
      </label>
    </div>
    <p class="text-xs text-slate-400">
      When enabled, users with valid IdP identities are automatically created in Chatwoot on their first login.
    </p>
  </div>
</template>

<script setup>
defineProps({
  modelValue: {
    type: Object,
    required: true,
  },
});

const emit = defineEmits(['update:modelValue']);
</script>
