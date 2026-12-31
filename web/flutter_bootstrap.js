{{flutter_js}}
{{flutter_build_config}}

_flutter.loader.load({
  config: {
    wasmAllowList: {
      blink: true,
      gecko: true,   // Bật Wasm cho Firefox
      webkit: true,  // Bật Wasm cho Safari / WebKit
      unknown: false,
    },
  },
});
