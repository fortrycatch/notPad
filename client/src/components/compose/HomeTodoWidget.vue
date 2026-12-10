<template>
  <div class="todo-widget">
    <div class="todo-widget-head">
      <div class="todo-widget-title-wrap">
        <span class="todo-widget-title">待办</span>
        <span v-if="totalActive > 0" class="todo-count">{{ totalActive }}</span>
      </div>
      <div class="todo-widget-head-actions">
        <v-btn variant="text" size="x-small" to="/todo">全部</v-btn>
        <v-btn
          :icon="collapsed ? 'mdi-chevron-down' : 'mdi-chevron-up'"
          variant="text"
          size="x-small"
          class="todo-collapse-btn"
          @click="collapsed = !collapsed"
        />
      </div>
    </div>

    <div v-show="!collapsed" class="todo-widget-body">
      <div v-if="lists.length > 1" class="todo-list-pills">
        <button
          type="button"
          class="todo-pill"
          :class="{ 'is-active': selectedListId === null }"
          @click="selectFilterList(null)"
        >
          全部
        </button>
        <button
          v-for="l in lists"
          :key="l.id"
          type="button"
          class="todo-pill"
          :class="{ 'is-active': selectedListId === l.id }"
          @click="selectFilterList(l.id)"
        >
          <span class="todo-pill-dot" :style="{ background: l.color }" />
          <span class="todo-pill-name">{{ l.name }}</span>
        </button>
      </div>

      <div v-if="canWrite && lists.length > 0" class="todo-quick-add">
        <input
          v-model="quickTitle"
          type="text"
          class="todo-quick-input"
          placeholder="添加待办…"
          :disabled="adding"
          @keydown.enter="handleQuickAddEnter"
        />
        <v-btn
          icon="mdi-plus"
          variant="text"
          size="x-small"
          :loading="adding"
          :disabled="!quickTitle.trim()"
          @click="submitQuickAdd"
        />
      </div>

      <div v-if="loading && items.length === 0" class="todo-widget-loading">
        <v-skeleton-loader v-for="i in 3" :key="i" type="list-item" />
      </div>

      <div v-else-if="lists.length === 0" class="todo-widget-empty">
        <span class="text-body-2 text-medium-emphasis">暂无列表</span>
        <v-btn
          v-if="canWrite"
          size="x-small"
          variant="tonal"
          color="primary"
          class="mt-2"
          :loading="creatingDefaultList"
          @click="createDefaultList"
        >
          新建列表
        </v-btn>
      </div>

      <div v-else-if="items.length === 0" class="todo-widget-empty">
        <span class="text-body-2 text-medium-emphasis">暂无待办</span>
      </div>

      <div v-else class="todo-items-scroll">
        <div
          v-for="item in items"
          :key="item.id"
          class="todo-row"
          :class="{ 'is-completing': completingIds.has(item.id) }"
        >
          <v-checkbox-btn
            :model-value="completingIds.has(item.id)"
            :color="item.color || item.list_color"
            :disabled="!canWrite || completingIds.has(item.id)"
            density="compact"
            class="todo-checkbox"
            @click.stop
            @update:model-value="markDone(item)"
          />

          <div class="todo-row-main" @click="goToTodo(item)">
            <div class="todo-row-title" :class="{ 'text-decoration-line-through': completingIds.has(item.id) }">
              {{ item.title }}
            </div>
            <div v-if="selectedListId === null && lists.length > 1" class="todo-row-list">
              <span class="todo-row-list-dot" :style="{ background: item.list_color }" />
              <span>{{ item.list_name }}</span>
            </div>
          </div>
        </div>

        <div v-if="hasMoreActive" class="todo-more-hint">
          <v-btn variant="text" size="x-small" color="primary" to="/todo">
            查看全部 ({{ currentScopeTotal }})
          </v-btn>
        </div>
      </div>
    </div>

    <v-snackbar v-model="snack.show" :color="snack.color" :timeout="3000" location="bottom right">
      <span>{{ snack.text }}</span>
      <template v-if="lastCompletedItem" #actions>
        <v-btn variant="text" size="small" @click="undoLastComplete">撤销</v-btn>
      </template>
    </v-snackbar>
  </div>
</template>

<script setup lang="ts">
import { computed, reactive, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { server } from '../../server'
import { useMainStore } from '../../store/mainStore'

interface TodoListSummary {
  id: string
  name: string
  color: string
  activeCount: number
}

interface ActiveTodoItem {
  id: string
  list_id: string
  list_name: string
  list_color: string
  title: string
  description: string
  done: number
  color: string | null
  refs: Array<{ type: string; refId: string; title: string }>
}

const DISPLAY_LIMIT = 15

const router = useRouter()
const mainStore = useMainStore()
const canWrite = computed(() => mainStore.canWriteWorkspace)

const loading = ref(false)
const collapsed = ref(false)
const lists = ref<TodoListSummary[]>([])
const items = ref<ActiveTodoItem[]>([])
const totalActive = ref(0)
const selectedListId = ref<string | null>(null)

const quickTitle = ref('')
const adding = ref(false)
const creatingDefaultList = ref(false)
const completingIds = ref(new Set<string>())
const lastCompletedItem = ref<ActiveTodoItem | null>(null)

const snack = reactive({ show: false, text: '', color: 'surface-variant' })
let fetchSeq = 0

const quickAddTargetList = computed(() => {
  if (selectedListId.value) {
    return lists.value.find((l) => l.id === selectedListId.value) ?? lists.value[0] ?? null
  }
  return lists.value[0] ?? null
})

const currentScopeTotal = computed(() => {
  if (!selectedListId.value) return totalActive.value
  return lists.value.find((l) => l.id === selectedListId.value)?.activeCount ?? items.value.length
})

const hasMoreActive = computed(() => currentScopeTotal.value > items.value.length)

function showToast(text: string, color = 'success', undoItem: ActiveTodoItem | null = null) {
  lastCompletedItem.value = undoItem
  snack.text = text
  snack.color = color
  snack.show = true
}

async function loadActive() {
  if (!mainStore.authenticated || !mainStore.authReady) return
  const seq = ++fetchSeq
  loading.value = true
  try {
    const res = await server.todo.listActive.query({
      limit: DISPLAY_LIMIT,
      listId: selectedListId.value,
    })
    if (seq !== fetchSeq) return
    lists.value = res.lists
    totalActive.value = res.totalActive
    items.value = res.items as ActiveTodoItem[]
    if (selectedListId.value && !lists.value.some((l) => l.id === selectedListId.value)) {
      selectedListId.value = null
    }
  } catch (err) {
    if (seq !== fetchSeq) return
    console.error('加载待办失败:', err)
  } finally {
    if (seq === fetchSeq) loading.value = false
  }
}

function selectFilterList(listId: string | null) {
  if (selectedListId.value === listId) return
  selectedListId.value = listId
  void loadActive()
}

function handleQuickAddEnter(e: KeyboardEvent) {
  if (e.isComposing || e.keyCode === 229) return
  e.preventDefault()
  void submitQuickAdd()
}

async function submitQuickAdd() {
  const title = quickTitle.value.trim()
  const target = quickAddTargetList.value
  if (!title || !target || adding.value || !canWrite.value) return

  adding.value = true
  try {
    await server.todo.createItem.mutate({
      listId: target.id,
      title,
    })
    quickTitle.value = ''
    await loadActive()
  } catch (err: any) {
    showToast(err?.message || '添加失败', 'error')
  } finally {
    adding.value = false
  }
}

async function createDefaultList() {
  if (creatingDefaultList.value || !canWrite.value) return
  creatingDefaultList.value = true
  try {
    await server.todo.createList.mutate({ name: '待办', color: '#2196f3' })
    await loadActive()
  } catch (err: any) {
    showToast(err?.message || '创建失败', 'error')
  } finally {
    creatingDefaultList.value = false
  }
}

async function markDone(item: ActiveTodoItem) {
  if (!canWrite.value || completingIds.value.has(item.id)) return
  const nextSet = new Set(completingIds.value)
  nextSet.add(item.id)
  completingIds.value = nextSet

  try {
    await server.todo.updateItem.mutate({ id: item.id, done: 1 })
    window.setTimeout(() => {
      items.value = items.value.filter((x) => x.id !== item.id)
      totalActive.value = Math.max(0, totalActive.value - 1)
      const list = lists.value.find((l) => l.id === item.list_id)
      if (list) list.activeCount = Math.max(0, list.activeCount - 1)
      const cleaned = new Set(completingIds.value)
      cleaned.delete(item.id)
      completingIds.value = cleaned
    }, 240)
    showToast(`已完成「${item.title}」`, 'success', item)
  } catch (err: any) {
    const cleaned = new Set(completingIds.value)
    cleaned.delete(item.id)
    completingIds.value = cleaned
    showToast(err?.message || '操作失败', 'error')
  }
}

async function undoLastComplete() {
  const target = lastCompletedItem.value
  if (!target) return
  lastCompletedItem.value = null
  snack.show = false
  try {
    await server.todo.updateItem.mutate({ id: target.id, done: 0 })
    await loadActive()
  } catch (err: any) {
    showToast(err?.message || '撤销失败', 'error')
  }
}

function goToTodo(item: ActiveTodoItem) {
  router.push({ path: '/todo', query: { list: item.list_id, item: item.id } })
}

watch(
  () => [mainStore.authenticated, mainStore.authReady] as const,
  ([auth, ready]) => {
    if (!ready) return
    if (!auth) {
      lists.value = []
      items.value = []
      totalActive.value = 0
      selectedListId.value = null
      return
    }
    void loadActive()
  },
  { immediate: true }
)

let lastWorkspaceId = mainStore.activeGroupId

watch(() => mainStore.refreshTrigger, () => {
  if (mainStore.activeGroupId !== lastWorkspaceId) {
    lastWorkspaceId = mainStore.activeGroupId
    selectedListId.value = null
  }
  void loadActive()
})
</script>

<style scoped>
.todo-widget {
  border-radius: 16px;
  background: rgb(var(--v-theme-surface));
  padding: 12px 14px;
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.todo-widget-head {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
}

.todo-widget-title-wrap {
  display: flex;
  align-items: center;
  gap: 6px;
}

.todo-widget-title {
  font-size: 15px;
  font-weight: 700;
}

.todo-count {
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.todo-widget-head-actions {
  display: flex;
  align-items: center;
  gap: 2px;
}

.todo-collapse-btn {
  display: none;
}

.todo-widget-body {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.todo-list-pills {
  display: flex;
  align-items: center;
  gap: 6px;
  overflow-x: auto;
  scrollbar-width: none;
}

.todo-list-pills::-webkit-scrollbar {
  display: none;
}

.todo-pill {
  display: inline-flex;
  align-items: center;
  gap: 5px;
  padding: 3px 9px;
  border-radius: 999px;
  border: none;
  background: rgba(var(--v-theme-on-surface), 0.06);
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 12px;
  cursor: pointer;
  white-space: nowrap;
}

.todo-pill.is-active {
  background: rgba(var(--v-theme-primary), 0.15);
  color: rgb(var(--v-theme-primary));
  font-weight: 600;
}

.todo-pill-dot {
  width: 7px;
  height: 7px;
  border-radius: 999px;
  flex-shrink: 0;
}

.todo-pill-name {
  max-width: 88px;
  overflow: hidden;
  text-overflow: ellipsis;
}

.todo-quick-add {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 2px 4px 2px 10px;
  border-radius: 10px;
  background: rgba(var(--v-theme-on-surface), 0.05);
}

.todo-quick-input {
  flex: 1;
  min-width: 0;
  border: none;
  outline: none;
  background: transparent;
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface));
}

.todo-quick-input::placeholder {
  color: rgba(var(--v-theme-on-surface), 0.42);
}

.todo-widget-loading {
  display: flex;
  flex-direction: column;
  gap: 4px;
}

.todo-widget-empty {
  display: flex;
  flex-direction: column;
  align-items: center;
  padding: 14px 8px;
}

.todo-items-scroll {
  display: flex;
  flex-direction: column;
  gap: 2px;
  max-height: 440px;
  overflow-y: auto;
}

.todo-row {
  display: flex;
  align-items: flex-start;
  gap: 4px;
  padding: 4px 6px 4px 0;
  border-radius: 10px;
  transition: background-color 0.14s ease, opacity 0.24s ease;
}

.todo-row:hover {
  background: rgba(var(--v-theme-on-surface), 0.05);
}

.todo-row.is-completing {
  opacity: 0.4;
}

.todo-checkbox {
  flex: 0 0 auto;
  margin-top: -2px;
}

.todo-row-main {
  flex: 1;
  min-width: 0;
  padding-top: 2px;
  cursor: pointer;
}

.todo-row-title {
  font-size: 13.5px;
  line-height: 1.4;
  word-break: break-word;
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
}

.todo-row-list {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  margin-top: 2px;
  font-size: 11.5px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.todo-row-list-dot {
  width: 6px;
  height: 6px;
  border-radius: 999px;
  flex-shrink: 0;
}

.todo-more-hint {
  display: flex;
  justify-content: center;
  padding-top: 4px;
}

@media (max-width: 1080px) {
  .todo-collapse-btn {
    display: inline-flex;
  }

  .todo-items-scroll {
    max-height: 240px;
  }
}
</style>
