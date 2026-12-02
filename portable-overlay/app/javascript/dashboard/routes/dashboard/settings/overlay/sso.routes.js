export default {
  path: 'overlay-sso',
  name: 'overlay_sso',
  meta: { permissions: ['administrator'] },
  component: () =>
    import(
      '../../../../components-next/overlay/sso/SamlSettingsPage.vue'
    ),
};
