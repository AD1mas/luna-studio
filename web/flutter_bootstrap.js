{{flutter_js}}
{{flutter_build_config}}

(() => {
  const version = '__LUNA_SW_VERSION__';
  window.lunaWorkerVersion = version;
  const status = document.getElementById('offline-status');
  let offlineReady = false;
  let statusTimer;
  const setStatus = (message, state) => {
    if (!status) return;
    window.clearTimeout(statusTimer);
    status.hidden = false;
    status.dataset.state = state;
    status.textContent = message;
    // This is a short-lived notice, not a persistent bottom navigation layer.
    statusTimer = window.setTimeout(() => {
      status.hidden = true;
    }, 4500);
  };

  const updateConnection = () => {
    if (!navigator.onLine) {
      setStatus(
        offlineReady
          ? 'Без інтернету · локальний режим'
          : 'Без інтернету · офлайн-копія ще не готова',
        offlineReady ? 'offline' : 'unavailable',
      );
    }
  };
  window.addEventListener('offline', updateConnection);
  window.addEventListener('online', () => {
    setStatus(
      offlineReady
        ? 'Офлайн-копія готова · з’єднання відновлено'
        : 'З’єднання відновлено · готую офлайн-копію',
      offlineReady ? 'ready' : 'preparing',
    );
  });

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      if (event.data?.type !== 'LUNA_OFFLINE_READY') return;
      offlineReady = true;
      setStatus(
        navigator.onLine
          ? 'Офлайн-копія готова'
          : 'Без інтернету · локальний режим',
        navigator.onLine ? 'ready' : 'offline',
      );
    });

    const scope = new URL('./', document.baseURI).pathname;
    const controller = navigator.serviceWorker.controller;
    const controllerVersion = controller
      ? new URL(controller.scriptURL).searchParams.get('v')
      : null;

    if (controllerVersion === version) {
      controller.postMessage({ type: 'LUNA_CHECK_OFFLINE_READY' });
      navigator.serviceWorker.getRegistration(scope)
        .then((registration) => registration?.update().catch(() => {}))
        .catch(() => {});
    } else {
      const workerUrl = new URL('luna_service_worker.js', document.baseURI);
      workerUrl.searchParams.set('v', version);
      navigator.serviceWorker.register(workerUrl, {
        scope,
        updateViaCache: 'none',
      }).then(async (registration) => {
        const installing = registration.installing;
        if (installing || !registration.active) {
          setStatus('Готую офлайн-копію Luma…', 'preparing');
        }

        if (installing) {
          installing.addEventListener('statechange', () => {
            if (installing.state === 'redundant') {
              setStatus(
                'Не вдалося завершити офлайн-кешування · перевір з’єднання й онови сторінку',
                'unavailable',
              );
            }
          });
        }

        let timeoutId;
        try {
          const ready = await Promise.race([
            navigator.serviceWorker.ready,
            new Promise((_, reject) => {
              timeoutId = setTimeout(
                () => reject(new Error('Offline worker activation timed out')),
                45000,
              );
            }),
          ]);
          const active = ready.active;
          const activeVersion = active
            ? new URL(active.scriptURL).searchParams.get('v')
            : null;
          if (activeVersion === version) {
            active.postMessage({ type: 'LUNA_CHECK_OFFLINE_READY' });
          } else if (!installing) {
            setStatus(
              'Офлайн-копія оновлюється · залиш сторінку відкритою',
              'preparing',
            );
          }
        } finally {
          clearTimeout(timeoutId);
        }
      }).catch(() => {
        setStatus(
          navigator.onLine
            ? 'Офлайн-копія ще не готова · залиш сторінку відкритою'
            : 'Офлайн-копія не збережена · потрібне з’єднання для першого запуску',
          'unavailable',
        );
      });
    }
  } else {
    setStatus('Цей браузер не підтримує офлайн-запуск Luma', 'unavailable');
  }
})();

_flutter.loader.load();
