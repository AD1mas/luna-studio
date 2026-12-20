try {
  await import('./assets/audio/spessa_bridge.js');
  globalThis.__lumaSpessaReadyResolve();
} catch (error) {
  globalThis.__lumaSpessaReadyReject(error);
}
