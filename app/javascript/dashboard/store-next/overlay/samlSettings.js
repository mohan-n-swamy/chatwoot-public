import { defineStore } from 'pinia';
import axios from 'axios';

export const useSamlSettingsStore = defineStore('overlaySamlSettings', {
  state: () => ({
    setting: null,
    loading: false,
    testResult: null,
  }),

  actions: {
    async fetchSettings(accountId) {
      this.loading = true;
      try {
        const { data } = await axios.get(
          `/api/v1/accounts/${accountId}/overlay/saml_settings`
        );
        this.setting = data.data;
      } catch (error) {
        this.setting = null;
        throw error;
      } finally {
        this.loading = false;
      }
    },

    async saveSettings(accountId, payload) {
      this.loading = true;
      try {
        const method = this.setting ? 'put' : 'post';
        const { data } = await axios[method](
          `/api/v1/accounts/${accountId}/overlay/saml_settings`,
          { saml_setting: payload }
        );
        this.setting = data.data;
        return data.data;
      } finally {
        this.loading = false;
      }
    },

    async uploadMetadata(accountId, file) {
      this.loading = true;
      try {
        const formData = new FormData();
        formData.append('file', file);
        const { data } = await axios.post(
          `/api/v1/accounts/${accountId}/overlay/saml_settings/upload_metadata`,
          formData,
          { headers: { 'Content-Type': 'multipart/form-data' } }
        );
        return data.data;
      } finally {
        this.loading = false;
      }
    },

    async deleteSettings(accountId) {
      this.loading = true;
      try {
        await axios.delete(
          `/api/v1/accounts/${accountId}/overlay/saml_settings`
        );
        this.setting = null;
      } finally {
        this.loading = false;
      }
    },

    async downloadSpMetadata(accountId) {
      const { data } = await axios.get(
        `/api/v1/accounts/${accountId}/overlay/saml_settings/sp_metadata`,
        { responseType: 'text' }
      );
      return data;
    },
  },
});
