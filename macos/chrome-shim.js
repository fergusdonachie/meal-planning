// Runs before the Morrisons companion's panel.js inside the Mac app's Shop window.
// Provides the small part of the Chrome extension API the panel uses, backed by the app:
// one "tab" (the Morrisons pane), app-stored settings, and script injection into that pane.
(() => {
  const handler = window.webkit.messageHandlers.shop;
  const call = async (message) => {
    const reply = await handler.postMessage(message);
    if (!reply?.ok) throw new Error(reply?.error || 'The Mac app could not complete that step.');
    return reply.value;
  };
  const listeners = { storage: [], updated: [], activated: [] };
  window.__shop = {
    storageChanged(changes) { listeners.storage.forEach((listener) => listener(changes, 'local')); },
    tabUpdated(change) { listeners.updated.forEach((listener) => listener(1, change)); },
    async importList(payload) {
      try {
        const { validateImport } = await import(new URL('model.js', location.href).href);
        const shoppingList = validateImport(payload);
        const { STORES } = await import(new URL('model.js', location.href).href);
        const store = STORES[payload?.store] ? { store: payload.store } : {};
        await chrome.storage.local.set({ shoppingList, checked: {}, activeIngredient: null, queries: {}, batch: null, ...store });
        return { ok: true, count: shoppingList.items.length };
      } catch (error) { return { ok: false, error: error.message }; }
    },
  };
  window.chrome = {
    runtime: { id: 'weekly-table-mac' },
    storage: {
      local: {
        get: (keys) => call({ op: 'storage.get', keys: [keys].flat() }),
        set: (patch) => call({ op: 'storage.set', patch }),
        setAccessLevel: async () => {},
      },
      onChanged: { addListener: (listener) => listeners.storage.push(listener) },
    },
    tabs: {
      query: async () => [await call({ op: 'tab' })],
      get: () => call({ op: 'tab' }),
      update: (_id, { url }) => call({ op: 'navigate', url }),
      create: ({ url }) => call({ op: 'navigate', url }),
      onUpdated: { addListener: (listener) => listeners.updated.push(listener) },
      onActivated: { addListener: (listener) => listeners.activated.push(listener) },
    },
    scripting: {
      executeScript: async ({ func, args = [] }) => [{ result: await call({ op: 'exec', source: func.toString(), args }) }],
    },
  };
})();
