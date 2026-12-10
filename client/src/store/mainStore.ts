import { defineStore } from "pinia";

const PRIMARY_CACHE_KEY = "cachedPrimaryColor";

export interface GroupInfo {
    id: string;
    name: string;
    role: string;
    avatar?: string;
    primaryColor?: string;
}

export const useMainStore = defineStore("main", {
    state: () => ({
        authenticated: false,
        authReady: false,
        token: localStorage.getItem("token") || "",
        darkMode: localStorage.getItem("darkMode") !== "false",
        refreshTrigger: 0,
        activeGroupId: null as string | null,
        groups: [] as GroupInfo[],
        userAvatar: '' as string,
        userPrimaryColor: '' as string,
        ossPublicHost: localStorage.getItem("ossPublicHost") || '',
        commandPaletteOpen: false,
    }),
    getters: {
        primaryColor(state): string {
            if (state.activeGroupId) {
                const g = state.groups.find(g => g.id === state.activeGroupId);
                if (g?.primaryColor) return g.primaryColor;
            }
            return state.userPrimaryColor;
        },
        activeGroup: (state) => state.groups.find(g => g.id === state.activeGroupId) ?? null,
        isGroupContext: (state) => state.activeGroupId !== null,
        canWriteWorkspace(state): boolean {
            if (!state.activeGroupId) return true;
            const g = state.groups.find(item => item.id === state.activeGroupId);
            return Boolean(g && ['owner', 'admin', 'editor'].includes(g.role));
        },
    },
    actions: {
        triggerRefresh() {
            this.refreshTrigger++
        },
        setAuthToken(token: string) {
            this.token = token;
            localStorage.setItem("token", token);
            this.authenticated = true;
            this.authReady = true;
        },
        handleUnauthorized() {
            this.authenticated = false;
            this.token = "";
            localStorage.removeItem("token");
            this.activeGroupId = null;
            localStorage.removeItem("activeGroupId");
            this.groups = [];
            this.userAvatar = "";
            this.userPrimaryColor = "";
            this.commandPaletteOpen = false;
        },
        openCommandPalette() {
            this.commandPaletteOpen = true;
        },
        closeCommandPalette() {
            this.commandPaletteOpen = false;
        },
        toggleCommandPalette() {
            this.commandPaletteOpen = !this.commandPaletteOpen;
        },
        setDarkMode(value: boolean) {
            this.darkMode = value;
            localStorage.setItem("darkMode", String(value));
        },
        toggleDarkMode() {
            this.setDarkMode(!this.darkMode);
        },
        setUserPrimaryColor(color: string) {
            this.userPrimaryColor = color;
            localStorage.setItem(PRIMARY_CACHE_KEY, color);
        },
        setOssPublicHost(host: string) {
            const normalized = host.replace(/\/+$/, '');
            this.ossPublicHost = normalized;
            if (normalized) {
                localStorage.setItem("ossPublicHost", normalized);
            } else {
                localStorage.removeItem("ossPublicHost");
            }
        },
        switchGroup(groupId: string | null) {
            this.activeGroupId = groupId;
            if (groupId) {
                localStorage.setItem("activeGroupId", groupId);
            } else {
                localStorage.removeItem("activeGroupId");
            }
            this.triggerRefresh();
        },
        setGroups(groups: GroupInfo[]) {
            this.groups = groups;
            if (this.activeGroupId && !groups.find(g => g.id === this.activeGroupId)) {
                this.switchGroup(null);
            }
        },
        restoreActiveGroup() {
            const saved = localStorage.getItem("activeGroupId");
            if (saved && this.groups.find(g => g.id === saved)) {
                this.activeGroupId = saved;
            } else if (saved) {
                localStorage.removeItem("activeGroupId");
                this.activeGroupId = null;
            }
        },
    }
});