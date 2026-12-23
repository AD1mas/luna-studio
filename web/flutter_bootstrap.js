{{flutter_js}}
{{flutter_build_config}}

(() => {
  const version = '__LUNA_SW_VERSION__';
  window.lunaWorkerVersion = version;
  const status = document.getElementById('offline-status');
  const setStatus = (message, state) => {
    if (!status) return;
    status.hidden = false;
    status.dataset.state = state;
    status.textContent = message;
  };

  const updateConnection = () => {
    if (!navigator.onLine) {
      setStatus('Без інтернету · локальний режим', 'offline');
    }
  };
  window.addEventListener('offline', updateConnection);
  window.addEventListener('online', () => {
    if (status?.dataset.state === 'offline') {
      setStatus('З’єднання відновлено', 'online');
    }
  });

  if ('serviceWorker' in navigator) {
    navigator.serviceWorker.addEventListener('message', (event) => {
      if (event.data?.type !== 'LUNA_OFFLINE_READY') return;
      const count = Number(event.data.files) || 0;
      setStatus(
        navigator.onLine
          ? `Офлайн-копія готова · ${count} файлів`
          : 'Без інтернету · локальний режим',
        navigator.onLine ? 'ready' : 'offline',
      );
    });

    const workerUrl = new URL('luna_service_worker.js', document.baseURI);
    workerUrl.searchParams.set('v', version);
    navigator.serviceWorker.register(workerUrl, {
      scope: new URL('./', document.baseURI).pathname,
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
  } else {
    setStatus('Цей браузер не підтримує офлайн-запуск Luma', 'unavailable');
  }
})();

_flutter.loader.load();
