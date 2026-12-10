<template>
    <v-app>
        <v-app-bar>
            <v-btn icon="mdi-menu" @click="drawer = !drawer"></v-btn>
            <v-toolbar-title class="app-bar-title">{{ title }}</v-toolbar-title>
            <template v-if="mainStore.authenticated">
                <button
                    type="button"
                    class="cmd-trigger-pill"
                    title="搜索 (Ctrl+K)"
                    @click="mainStore.openCommandPalette()"
                >
                    <v-icon size="18" class="cmd-trigger-icon">mdi-magnify</v-icon>
                    <span class="cmd-trigger-text">搜索…</span>
                    <kbd class="cmd-trigger-kbd">{{ shortcutHint }}</kbd>
                </button>
                <v-btn
                    icon="mdi-magnify"
                    class="cmd-trigger-mobile"
                    title="搜索"
                    @click="mainStore.openCommandPalette()"
                />
            </template>
            <slot name="bar" />
        </v-app-bar>
        <v-navigation-drawer v-model="drawer" expand-on-hover :permanent="!isMobile" :rail="!isMobile"
            :temporary="isMobile">
            <slot name="drawer" />
        </v-navigation-drawer>
        <v-main class="v-main-flex">
            <div class="main">
                <slot />
                <div v-if="!mainStore.authReady" class="d-flex align-center justify-center flex-grow-1 py-12">
                    <v-progress-circular indeterminate color="primary" size="40" />
                </div>
                <router-view v-else-if="mainStore.authenticated" v-slot="{ Component }">
                    <!-- <transition name="slide-fade" mode="out-in"> -->
                        <component :is="Component" />
                    <!-- </transition> -->
                </router-view>
            </div>
        </v-main>
        <Auth v-if="mainStore.authReady && !mainStore.authenticated" />
        <CommandPalette v-if="mainStore.authenticated" />
    </v-app>

</template>

<script setup lang="ts">
import { ref, onMounted, onUnmounted } from 'vue';
import Auth from '../compose/Auth.vue';
import CommandPalette from '../compose/CommandPalette.vue';
import { useMainStore } from '../../store/mainStore';
const mainStore = useMainStore();
// const auth = ref(true);
const drawer = ref(false);
defineProps<{
    title: string;
}>();
const isMac = typeof navigator !== 'undefined' && /mac/i.test(navigator.platform || navigator.userAgent);
const shortcutHint = isMac ? '⌘K' : 'Ctrl K';
const isMobile = ref(false);
const handleResize = () => {
    isMobile.value = window.innerWidth < 1000;
};
onMounted(() => {
    handleResize();
    window.addEventListener('resize', handleResize);
});
onUnmounted(() => {
    window.removeEventListener('resize', handleResize);
});
</script>

<style scoped>
.app-bar-title {
    min-width: 0;
}

.cmd-trigger-pill {
    display: inline-flex;
    align-items: center;
    gap: 8px;
    height: 34px;
    min-width: 170px;
    max-width: 220px;
    padding: 0 8px 0 11px;
    margin-right: 4px;
    border-radius: 10px;
    border: 1px solid rgba(var(--v-theme-on-surface), 0.12);
    background: rgba(var(--v-theme-on-surface), 0.05);
    color: rgb(var(--v-theme-on-surface-variant));
    font-size: 13px;
    cursor: pointer;
    transition: background-color 0.15s ease, border-color 0.15s ease;
}

.cmd-trigger-pill:hover {
    background: rgba(var(--v-theme-on-surface), 0.09);
    border-color: rgba(var(--v-theme-primary), 0.45);
}

.cmd-trigger-icon {
    flex-shrink: 0;
}

.cmd-trigger-text {
    flex: 1;
    text-align: left;
    white-space: nowrap;
    overflow: hidden;
    text-overflow: ellipsis;
}

.cmd-trigger-kbd {
    flex-shrink: 0;
    font-family: inherit;
    font-size: 11px;
    font-weight: 600;
    padding: 1px 6px;
    border-radius: 5px;
    background: rgba(var(--v-theme-on-surface), 0.08);
    border: 1px solid rgba(var(--v-theme-on-surface), 0.12);
    color: rgb(var(--v-theme-on-surface-variant));
}

.cmd-trigger-mobile {
    display: none;
}

@media (max-width: 680px) {
    .cmd-trigger-pill {
        display: none;
    }

    .cmd-trigger-mobile {
        display: inline-flex;
    }
}

.v-main-flex {
    display: flex;
    flex-direction: column;
    min-height: 0;
}
.main {
    padding: 10px;
    flex: 1 1 auto;
    min-height: 0;
    display: flex;
    flex-direction: column;
}
</style>