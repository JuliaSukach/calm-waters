/** @type {import('@bacons/apple-targets/app.plugin').ConfigFunction} */
module.exports = (config) => ({
  type: 'widget',
  name: 'CalmWatersWidget',
  icon: '../../assets/icon.png',
  deploymentTarget: '17.0',
  colors: {
    $accent: '#8fd8cb',
    $widgetBackground: '#12505c',
  },
  entitlements: {
    'com.apple.security.application-groups':
      config.ios.entitlements['com.apple.security.application-groups'],
  },
});
