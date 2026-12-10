<template>
    <v-app>
        <v-app-bar>
            <v-btn icon="mdi-menu" @click="drawer = !drawer"></v-btn>
            <v-toolbar-title>{{ title }}</v-toolbar-title>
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
    </v-app>

</template>

<script setup lang="ts">
import { ref, onMounted, onUnmounted } from 'vue';
import Auth from '../compose/Auth.vue';
import { useMainStore } from '../../store/mainStore';
const mainStore = useMainStore();
// const auth = ref(true);
const drawer = ref(false);
defineProps<{
    title: string;
}>();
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