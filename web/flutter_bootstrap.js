{{flutter_js}}
{{flutter_build_config}}

// The worker installed by this bootstrap already belongs to this page.
window.lunaWorkerVersion = String({{flutter_service_worker_version}});
_flutter.loader.load({
  serviceWorkerSettings: {serviceWorkerVersion: window.lunaWorkerVersion}
});
