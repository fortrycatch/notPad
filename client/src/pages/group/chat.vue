<script setup lang="ts">
import { ref, watch, onMounted, onUnmounted, nextTick, computed } from 'vue';
import { useRouter } from 'vue-router';
import { useMainStore } from '../../store/mainStore';
import { server } from '../../server';
import { withOssImageResize } from '../../utils/assetUrl';

type ChatMsg = {
  id: string;
  group_id: string;
  user_id: string;
  user_name: string;
  user_avatar?: string;
  content: string;
  created_at: string;
};

function avatarThumb(url: string | undefined) {
  return withOssImageResize(url, 80);
}

const mainStore = useMainStore();
const router = useRouter();
const PAGE_SIZE = 50;
const messages = ref<ChatMsg[]>([]);
const loading = ref(true);
const loadingHistory = ref(false);
const hasMoreHistory = ref(false);
const sending = ref(false);
const draft = ref('');
const snackError = ref(false);
const snackErrorText = ref('');
const listEl = ref<HTMLElement | null>(null);
let es: EventSource | null = null;
let reconnectTimer: ReturnType<typeof setTimeout> | null = null;
let reconnectAttempt = 0;
let connectSeq = 0;
let hasConnectedOnce = false;
let unmounted = false;

const groupId = computed(() => mainStore.activeGroupId);

const canPost = computed(() => {
  const r = mainStore.activeGroup?.role;
  return Boolean(r && ['owner', 'admin', 'editor'].includes(r));
});

function buildStreamUrl(ticket: string) {
  const base = import.meta.env.DEV ? 'http://localhost:4000' : '';
  const q = new URLSearchParams({ ticket });
  return `${base}/api/group-chat/stream?${q}`;
}

function mergeIncoming(msg: ChatMsg) {
  if (messages.value.some(m => m.id === msg.id)) return;
  messages.value.push({ ...msg, user_avatar: msg.user_avatar ?? '' });
  void scrollBottom();
}

async function scrollBottom() {
  await nextTick();
  const el = listEl.value;
  if (el) el.scrollTop = el.scrollHeight;
}

async function load() {
  const gid = groupId.value;
  if (!gid) {
    messages.value = [];
    hasMoreHistory.value = false;
    return;
  }
  loading.value = true;
  try {
    const rows = await server.groupChat.list.query({ groupId: gid, limit: PAGE_SIZE });
    if (groupId.value !== gid) return;
    messages.value = rows;
    hasMoreHistory.value = rows.length >= PAGE_SIZE;
    await scrollBottom();
  } catch (err: any) {
    if (groupId.value !== gid) return;
    snackErrorText.value = err?.message || '加载聊天记录失败';
    snackError.value = true;
  } finally {
    if (groupId.value === gid) loading.value = false;
  }
}

async function loadEarlier() {
  const gid = groupId.value;
  const oldest = messages.value[0];
  if (!gid || !oldest || loadingHistory.value || !hasMoreHistory.value) return;

  const el = listEl.value;
  const prevScrollHeight = el?.scrollHeight ?? 0;
  const prevScrollTop = el?.scrollTop ?? 0;

  loadingHistory.value = true;
  try {
    const older = await server.groupChat.list.query({
      groupId: gid,
      beforeId: oldest.id,
      limit: PAGE_SIZE,
    });
    if (groupId.value !== gid) return;
    const existingIds = new Set(messages.value.map(m => m.id));
    const uniqueOlder = older.filter(m => !existingIds.has(m.id));
    if (uniqueOlder.length > 0) {
      messages.value = [...uniqueOlder, ...messages.value];
      await nextTick();
      if (el && groupId.value === gid) {
        el.scrollTop = prevScrollTop + (el.scrollHeight - prevScrollHeight);
      }
    }
    hasMoreHistory.value = older.length >= PAGE_SIZE;
  } catch (err: any) {
    if (groupId.value !== gid) return;
    snackErrorText.value = err?.message || '加载更早消息失败';
    snackError.value = true;
  } finally {
    loadingHistory.value = false;
  }
}

async function backfillLatest(gid: string) {
  try {
    const latest = await server.groupChat.list.query({ groupId: gid, limit: PAGE_SIZE });
    if (groupId.value !== gid) return;
    const existingIds = new Set(messages.value.map(m => m.id));
    const added = latest.filter(m => !existingIds.has(m.id));
    if (added.length > 0) {
      const merged = [...messages.value, ...added].sort((a, b) =>
        (Date.parse(a.created_at) - Date.parse(b.created_at)) || a.id.localeCompare(b.id)
      );
      messages.value = merged;
      void scrollBottom();
    }
  } catch { /* ignore backfill failure */ }
}

function closeEs() {
  if (reconnectTimer) {
    clearTimeout(reconnectTimer);
    reconnectTimer = null;
  }
  es?.close();
  es = null;
}

function scheduleReconnect(seq: number) {
  if (unmounted || seq !== connectSeq) return;
  const delay = Math.min(2000 * 2 ** reconnectAttempt, 30_000);
  reconnectAttempt++;
  reconnectTimer = setTimeout(() => {
    reconnectTimer = null;
    if (!unmounted && seq === connectSeq) {
      void connectEs();
    }
  }, delay);
}

async function connectEs() {
  closeEs();
  const seq = ++connectSeq;
  const gid = groupId.value;
  if (!gid || !mainStore.token || unmounted) return;

  try {
    const { ticket } = await server.groupChat.createStreamTicket.mutate({ groupId: gid });
    if (unmounted || seq !== connectSeq || groupId.value !== gid) return;

    const source = new EventSource(buildStreamUrl(ticket));
    es = source;
    source.onopen = () => {
      const isReconnect = hasConnectedOnce;
      hasConnectedOnce = true;
      reconnectAttempt = 0;
      if (isReconnect) {
        void backfillLatest(gid);
      }
    };
    source.onmessage = (ev) => {
      try {
        const data = JSON.parse(ev.data) as { type: string; message?: ChatMsg };
        if (data.type === 'message' && data.message) mergeIncoming(data.message);
      } catch { /* ignore */ }
    };
    source.onerror = () => {
      // 单次票据不可复用，断线后主动关闭并重新申请新票据重连
      if (es === source) {
        source.close();
        es = null;
        scheduleReconnect(seq);
      }
    };
  } catch (err: any) {
    const code = err?.data?.code;
    // 无权限/未登录时停止重连
    if (code === 'FORBIDDEN' || code === 'UNAUTHORIZED') return;
    scheduleReconnect(seq);
  }
}

function handleEnter(event: KeyboardEvent) {
  if (event.isComposing || event.keyCode === 229) return;
  event.preventDefault();
  void send();
}

async function send() {
  const gid = groupId.value;
  const t = draft.value.trim();
  if (!gid || !t || sending.value || !canPost.value) return;
  sending.value = true;
  try {
    const msg = await server.groupChat.send.mutate({ groupId: gid, content: t });
    draft.value = '';
    if (groupId.value === gid) mergeIncoming(msg);
  } catch (err: any) {
    snackErrorText.value = err?.message || '发送消息失败';
    snackError.value = true;
  } finally {
    sending.value = false;
  }
}

watch(groupId, (gid) => {
  reconnectAttempt = 0;
  hasConnectedOnce = false;
  if (!gid) {
    closeEs();
    messages.value = [];
    hasMoreHistory.value = false;
    router.replace('/group');
    return;
  }
  void load();
  void connectEs();
});

onMounted(() => {
  if (!mainStore.activeGroupId) {
    router.replace('/group');
    return;
  }
  void load();
  void connectEs();
});

onUnmounted(() => {
  unmounted = true;
  connectSeq++;
  closeEs();
});
</script>

<template>
  <div class="group-chat">
    <!-- <header class="channel-header d-flex align-center ga-2">
      <v-icon size="22" color="medium-emphasis">mdi-pound</v-icon>
      <span class="text-subtitle-1 font-weight-semibold">群聊</span>
    </header> -->

    <div ref="listEl" class="messages">
      <div v-if="loading" class="messages-loading text-medium-emphasis">加载中…</div>
      <div v-else class="messages-stack">
        <div v-if="hasMoreHistory" class="d-flex justify-center py-2">
          <v-btn
            variant="text"
            size="small"
            prepend-icon="mdi-history"
            :loading="loadingHistory"
            @click="loadEarlier"
          >
            加载更早消息
          </v-btn>
        </div>
        <div v-if="messages.length === 0" class="empty-hint text-medium-emphasis">
          暂无消息，说点什么吧
        </div>
        <div
          v-for="m in messages"
          :key="m.id"
          class="chat-row d-flex ga-3 align-start"
        >
          <v-avatar size="40" color="primary" variant="tonal" class="flex-shrink-0 mt-0">
            <v-img v-if="m.user_avatar" :src="avatarThumb(m.user_avatar)" cover />
            <v-icon v-else size="22">mdi-account</v-icon>
          </v-avatar>
          <div class="chat-body flex-grow-1 min-w-0">
            <div class="chat-meta text-caption text-medium-emphasis">
              <span class="font-weight-medium text-high-emphasis">{{ m.user_name || m.user_id.slice(0, 8) }}</span>
              <span class="ml-2">{{ new Date(m.created_at).toLocaleString() }}</span>
            </div>
            <div class="text-body-2 text-pre-wrap">{{ m.content }}</div>
          </div>
        </div>
      </div>
    </div>

    <footer class="composer d-flex align-center ga-2">
      <v-textarea
        v-model="draft"
        variant="solo-filled"
        flat
        rounded="lg"
        density="comfortable"
        rows="1"
        hide-details
        auto-grow
        max-rows="6"
        :placeholder="canPost ? '输入消息' : '只读成员无法发言'"
        class="composer-input flex-grow-1"
        :disabled="sending || !canPost"
        @keydown.enter.exact="handleEnter"
      />
      <v-btn
        icon="mdi-send"
        color="primary"
        variant="flat"
        rounded="lg"
        :loading="sending"
        :disabled="!canPost || !draft.trim()"
        class="flex-shrink-0"
        @click="send"
      />
    </footer>

    <v-snackbar v-model="snackError" color="error" :timeout="3000">
      {{ snackErrorText }}
    </v-snackbar>
  </div>
</template>

<style scoped>
.group-chat {
  flex: 1 1 0;
  min-height: 0;
  display: flex;
  flex-direction: column;
  margin: -10px;
  width: calc(100% + 20px);
  overflow: hidden;
  background: rgb(var(--v-theme-surface));
}

.channel-header {
  flex-shrink: 0;
  padding: 10px 16px;
  border-bottom: thin solid rgba(var(--v-border-color), var(--v-border-opacity));
}

.messages {
  flex: 1 1 0;
  min-height: 0;
  overflow-y: auto;
  overflow-x: hidden;
  display: flex;
  flex-direction: column;
  padding: 8px 16px 4px;
}

.messages-loading {
  flex: 1;
  display: flex;
  align-items: center;
  justify-content: center;
  min-height: 120px;
}

.messages-stack {
  margin-top: auto;
  width: 100%;
  display: flex;
  flex-direction: column;
  padding-bottom: 8px;
}

.chat-row + .chat-row {
  margin-top: 12px;
}

.empty-hint {
  padding: 12px 0 8px;
  text-align: center;
}

.composer {
  flex-shrink: 0;
  padding: 12px 16px 16px;
  border-top: thin solid rgba(var(--v-border-color), var(--v-border-opacity));
  background: rgb(var(--v-theme-surface));
}

.composer-input :deep(.v-field) {
  box-shadow: none;
}

.text-pre-wrap {
  white-space: pre-wrap;
  word-break: break-word;
}
</style>
