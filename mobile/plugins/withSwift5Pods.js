// Builds CocoaPods dependencies in Swift 5 language mode.
// Newer Xcode versions compile some Expo pods in Swift 6 mode, where data-race
// diagnostics (e.g. "sending 'slot' risks causing data races") are errors.
const { withPodfile } = require('expo/config-plugins');

const MARKER = '# calm-waters: swift5-pods';
const BLOCK = `
    ${MARKER}
    installer.pods_project.targets.each do |pod_target|
      pod_target.build_configurations.each do |build_config|
        build_config.build_settings['SWIFT_VERSION'] = '5.0'
        build_config.build_settings['SWIFT_STRICT_CONCURRENCY'] = 'minimal'
      end
    end
`;

module.exports = function withSwift5Pods(config) {
  return withPodfile(config, (cfg) => {
    let src = cfg.modResults.contents;
    if (!src.includes(MARKER)) {
      const hook = /post_install do \|installer\|\n/;
      if (hook.test(src)) {
        src = src.replace(hook, (m) => m + BLOCK);
      } else {
        src += `\npost_install do |installer|${BLOCK}end\n`;
      }
      cfg.modResults.contents = src;
    }
    return cfg;
  });
};
