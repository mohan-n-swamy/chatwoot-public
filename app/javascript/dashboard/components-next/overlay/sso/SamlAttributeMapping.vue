<template>
  <div class="rounded-lg border border-slate-200 bg-white p-4">
    <h3 class="text-sm font-semibold text-slate-700">Attribute Mapping</h3>
    <p class="mt-1 text-xs text-slate-400">
      Map SAML response attributes to Chatwoot user fields.
    </p>

    <div class="mt-3 space-y-2">
      <div
        v-for="(value, key, index) in localMappings"
        :key="index"
        class="flex items-center gap-2"
      >
        <input
          :value="key"
          class="block w-1/2 rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
          placeholder="SAML attribute name"
          @input="updateKey(key, $event.target.value, value)"
        />
        <span class="text-slate-400">-></span>
        <select
          :value="value"
          class="block w-1/3 rounded-md border-slate-300 text-sm shadow-sm focus:border-blue-500 focus:ring-blue-500"
          @change="updateValue(key, $event.target.value)"
        >
          <option value="email">Email</option>
          <option value="name">Name</option>
          <option value="role">Role</option>
        </select>
        <button
          class="text-red-400 hover:text-red-600"
          title="Remove mapping"
          @click="removeMapping(key)"
        >
          <svg class="h-4 w-4" fill="none" viewBox="0 0 24 24" stroke="currentColor">
            <path stroke-linecap="round" stroke-linejoin="round" stroke-width="2" d="M6 18L18 6M6 6l12 12" />
          </svg>
        </button>
      </div>
    </div>

    <button
      class="mt-3 text-sm text-blue-600 hover:underline"
      @click="addMapping"
    >
      + Add attribute mapping
    </button>
  </div>
</template>

<script setup>
import { reactive, watch } from 'vue';

const props = defineProps({
  modelValue: {
    type: Object,
    default: () => ({}),
  },
});

const emit = defineEmits(['update:modelValue']);

const localMappings = reactive({ ...props.modelValue });

watch(
  () => props.modelValue,
  (newVal) => {
    Object.keys(localMappings).forEach((k) => delete localMappings[k]);
    Object.assign(localMappings, newVal);
  }
);

function emitUpdate() {
  emit('update:modelValue', { ...localMappings });
}

function addMapping() {
  const key = `attribute_${Object.keys(localMappings).length + 1}`;
  localMappings[key] = 'email';
  emitUpdate();
}

function removeMapping(key) {
  delete localMappings[key];
  emitUpdate();
}

function updateKey(oldKey, newKey, value) {
  if (oldKey !== newKey) {
    delete localMappings[oldKey];
    localMappings[newKey] = value;
    emitUpdate();
  }
}

function updateValue(key, value) {
  localMappings[key] = value;
  emitUpdate();
}
</script>
