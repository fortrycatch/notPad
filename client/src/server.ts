import type { AppRouter } from '@zkit/server';
import { createTRPCProxyClient, httpBatchLink } from '@trpc/client';
import { useMainStore } from './store/mainStore';

let serverURL = "/trpc"
if(import.meta.env.MODE == "development"){
  serverURL = `http://localhost:${4000}/trpc`
}

let recoveringGroupAccess = false;

function inspectErrorPayload(payload: unknown) {
  const items = Array.isArray(payload) ? payload : [payload];
  let unauthorized = false;
  let groupDenied = false;

  for (const item of items) {
    const err = (item as any)?.error;
    const code = err?.data?.code;
    const msg = typeof err?.message === 'string' ? err.message : '';
    if (code === 'UNAUTHORIZED') {
      unauthorized = true;
    }
    if (code === 'FORBIDDEN' && msg.includes('无权访问该群组')) {
      groupDenied = true;
    }
  }

  return { unauthorized, groupDenied };
}

const server = createTRPCProxyClient<AppRouter>({
  links: [
    httpBatchLink({ 
      url: serverURL,
      headers: () => {
        const mainStore = useMainStore();
        const h: Record<string, string> = {};
        if (mainStore.token) h.token = mainStore.token;
        if (mainStore.activeGroupId) h['x-group-id'] = mainStore.activeGroupId;
        return h;
      },
      fetch: async (url, options) => {
        const response = await globalThis.fetch(url, options);
        if (!response.ok || response.status === 207) {
          const mainStore = useMainStore();
          if (response.status === 401) {
            if (mainStore.authenticated) {
              mainStore.handleUnauthorized();
            }
          } else {
            try {
              const body = await response.clone().json();
              const { unauthorized, groupDenied } = inspectErrorPayload(body);
              if (unauthorized && mainStore.authenticated) {
                mainStore.handleUnauthorized();
              } else if (groupDenied && mainStore.activeGroupId && !recoveringGroupAccess) {
                recoveringGroupAccess = true;
                mainStore.switchGroup(null);
                server.group.list.query()
                  .then((groups) => {
                    mainStore.setGroups(groups.map(g => ({
                      id: g.id, name: g.name, role: g.role,
                      avatar: (g as any).meta?.avatar,
                      primaryColor: (g as any).meta?.primaryColor,
                    })));
                  })
                  .catch(() => {})
                  .finally(() => { recoveringGroupAccess = false; });
              }
            } catch { /* ignore non-JSON responses */ }
          }
        }
        return response;
      }
    }),
  ],
})

export {
    server,
}