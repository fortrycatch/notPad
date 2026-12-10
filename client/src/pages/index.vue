<template>
  <v-container class="workbench-page" fluid>
    <template v-if="!authReady">
      <div class="timeline-skeleton">
        <v-skeleton-loader v-for="i in 5" :key="i" type="list-item-two-line" class="skeleton-item" />
      </div>
    </template>

    <template v-else-if="!authenticated">
      <div class="d-none" aria-hidden="true" />
    </template>

    <div v-else class="workbench-grid" :class="{ 'no-capture': !canWrite }">
      <section v-if="canWrite" class="workbench-capture">
        <QuickCaptureBox @captured="handleCaptured" />
      </section>

      <aside class="workbench-aside">
        <HomeTodoWidget />
      </aside>

      <section class="workbench-timeline">
        <div class="filter-chips-scroll">
          <v-chip
            v-for="opt in filterOptions"
            :key="opt.value"
            size="small"
            :color="activeFilter === opt.value ? 'primary' : undefined"
            :variant="activeFilter === opt.value ? 'elevated' : 'outlined'"
            @click="selectFilter(opt.value)"
          >
            {{ opt.label }}
          </v-chip>
        </div>

        <template v-if="loading && items.length === 0">
          <div class="timeline-skeleton">
            <v-skeleton-loader v-for="i in 5" :key="i" type="list-item-two-line" class="skeleton-item" />
          </div>
        </template>

        <template v-else-if="items.length === 0">
          <div class="empty-state">
            <v-icon size="48" color="primary" class="mb-3">mdi-clock-outline</v-icon>
            <div class="text-body-1 text-medium-emphasis">暂无内容</div>
          </div>
        </template>

        <template v-else>
          <template v-for="(group, gi) in groupedItems" :key="gi">
            <div class="date-label">{{ group.label }}</div>
            <div class="timeline-group">
              <template
                v-for="item in group.items"
                :key="item.type + '-' + item.id"
              >
                <div v-if="isMurmur(item)" class="murmur-entry" @click="handleClick(item)">
                  <div class="murmur-content">
                    <v-icon size="16" class="murmur-icon">mdi-flash-outline</v-icon>
                    <span class="murmur-text">{{ displayName(item) }}</span>
                  </div>
                  <span class="murmur-time">{{ formatTime(item.created_at) }}</span>
                </div>

                <div v-else class="timeline-entry" @click="handleClick(item)">
                  <div class="entry-icon" :class="'entry-icon--' + item.type">
                    <v-icon size="20">{{ typeIcon(item) }}</v-icon>
                  </div>

                  <div class="entry-body">
                    <div class="entry-header">
                      <span class="entry-name">{{ displayName(item) }}</span>
                      <span class="entry-time">{{ formatTime(item.created_at) }}</span>
                    </div>

                    <div v-if="item.type === 'note' && cleanNoteSummary(item.summary)" class="entry-summary">
                      {{ cleanNoteSummary(item.summary) }}
                    </div>

                    <div v-if="item.type === 'note' && noteImageThumbSrc(item.summary)" class="entry-thumb">
                      <v-img
                        :src="noteImageThumbSrc(item.summary)"
                        :alt="item.name"
                        cover
                        class="thumb-img"
                      >
                        <template #placeholder>
                          <div class="d-flex align-center justify-center fill-height">
                            <v-progress-circular size="20" width="2" indeterminate color="grey" />
                          </div>
                        </template>
                      </v-img>
                    </div>

                    <div v-if="item.type === 'bookmark' && item.summary" class="entry-summary">
                      {{ item.summary }}
                    </div>

                    <div v-if="item.type === 'image' && item.summary" class="entry-summary">
                      {{ item.summary }}
                    </div>

                    <div v-if="item.type === 'image' && item.url" class="entry-thumb">
                      <v-img
                        :src="imageThumbSrc(item)"
                        :alt="item.name"
                        cover
                        class="thumb-img"
                      >
                        <template #placeholder>
                          <div class="d-flex align-center justify-center fill-height">
                            <v-progress-circular size="20" width="2" indeterminate color="grey" />
                          </div>
                        </template>
                      </v-img>
                    </div>

                    <div
                      v-if="item.type === 'bookmark' && item.bookmark_subtype === 'image' && bookmarkThumbSrc(item)"
                      class="entry-thumb"
                    >
                      <v-img
                        :src="bookmarkThumbSrc(item)"
                        :alt="item.name"
                        cover
                        class="thumb-img"
                      >
                        <template #placeholder>
                          <div class="d-flex align-center justify-center fill-height">
                            <v-progress-circular size="20" width="2" indeterminate color="grey" />
                          </div>
                        </template>
                      </v-img>
                    </div>

                    <div v-if="item.size > 0" class="entry-meta">
                      {{ formatSize(item.size) }}
                    </div>
                  </div>
                </div>
              </template>
            </div>
          </template>

          <div v-if="loadingMore" class="timeline-loading">
            <v-progress-circular size="24" width="2" indeterminate color="primary" />
            <span class="text-body-2 text-medium-emphasis">加载更多...</span>
          </div>
          <div v-else-if="!hasMore" class="timeline-end text-body-2 text-medium-emphasis">
            没有更多了
          </div>
        </template>
      </section>
    </div>
  </v-container>

  <ImagePreviewDialog
    v-model="showImagePreview"
    :image-url="previewImageUrl"
    :image-name="previewImageName"
    :image-id="previewImageId"
    :image-size="previewImageSize"
    :image-date="previewImageDate"
    :image-remark="previewImageRemark"
    @renamed="loadInitial"
    @remark-updated="loadInitial"
    @deleted="loadInitial"
  />

  <FileDownloadDialog
    v-model="showFileDialog"
    :file-id="fileDialogId"
    :file-name="fileDialogName"
    :file-url="fileDialogUrl"
    :file-size="fileDialogSize"
    :mime-type="fileDialogMimeType"
  />

  <v-snackbar v-model="showLoadError" color="error" :timeout="3000" location="top">
    {{ loadErrorText }}
  </v-snackbar>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { storeToRefs } from 'pinia'
import { useRouter } from 'vue-router'
import { useMainStore } from '../store/mainStore'
import { server } from '../server'
import QuickCaptureBox from '../components/compose/QuickCaptureBox.vue'
import HomeTodoWidget from '../components/compose/HomeTodoWidget.vue'
import ImagePreviewDialog from '../components/compose/ImagePreviewDialog.vue'
import FileDownloadDialog from '../components/compose/FileDownloadDialog.vue'
import { formatFileSize } from '../utils/format'
import { resolveAssetUrl, withOssImageResize } from '../utils/assetUrl'

type BookmarkSubtype = 'url' | 'image' | 'note' | 'file'
type TimelineFilter = 'all' | 'note' | 'murmur' | 'image' | 'file' | 'bookmark'

interface TimelineItem {
  type: 'note' | 'image' | 'file' | 'bookmark'
  id: string
  name: string
  summary: string
  url: string | null
  public_url?: string | null
  size: number
  created_at: string
  bookmark_subtype?: BookmarkSubtype | null
  ref_id?: string | null
}

interface TimelineGroup {
  label: string
  items: TimelineItem[]
}

const PAGE_SIZE = 30
const MD_IMAGE_RE = /!\[[^\]]*\]\((https?:\/\/[^)\s]+)\)/

const filterOptions: Array<{ value: TimelineFilter; label: string }> = [
  { value: 'all', label: '全部' },
  { value: 'note', label: '笔记' },
  { value: 'murmur', label: '闪念' },
  { value: 'image', label: '图片' },
  { value: 'file', label: '文件' },
  { value: 'bookmark', label: '书签' },
]

const router = useRouter()
const mainStore = useMainStore()
const { authenticated, authReady } = storeToRefs(mainStore)
const canWrite = computed(() => mainStore.canWriteWorkspace)

const activeFilter = ref<TimelineFilter>('all')
const items = ref<TimelineItem[]>([])
const page = ref(0)
const loading = ref(false)
const loadingMore = ref(false)
const hasMore = ref(true)
const showLoadError = ref(false)
const loadErrorText = ref('')
let fetchSeq = 0

const groupedItems = computed<TimelineGroup[]>(() => {
  const now = new Date()
  const todayStr = toDateKey(now)
  const yesterday = new Date(now)
  yesterday.setDate(yesterday.getDate() - 1)
  const yesterdayStr = toDateKey(yesterday)

  const map = new Map<string, TimelineItem[]>()

  for (const item of items.value) {
    const key = toDateKey(new Date(item.created_at))
    let arr = map.get(key)
    if (!arr) {
      arr = []
      map.set(key, arr)
    }
    arr.push(item)
  }

  const groups: TimelineGroup[] = []
  for (const [key, list] of map) {
    let label: string
    if (key === todayStr) {
      label = '今天'
    } else if (key === yesterdayStr) {
      label = '昨天'
    } else {
      label = key
    }
    groups.push({ label, items: list })
  }
  return groups
})

const toDateKey = (d: Date) => {
  const y = d.getFullYear()
  const m = String(d.getMonth() + 1).padStart(2, '0')
  const day = String(d.getDate()).padStart(2, '0')
  return `${y}-${m}-${day}`
}

const isMurmur = (item: TimelineItem) => item.type === 'note' && !item.summary?.trim()

const cleanNoteSummary = (raw: string) => {
  if (!raw) return ''
  return raw
    .replace(/```notecard[\s\S]*?```/g, '[卡片]')
    .replace(/!\[[^\]]*\]\([^)]+\)/g, '')
    .replace(/\s+/g, ' ')
    .trim()
}

const noteImageThumbSrc = (raw: string) => {
  if (!raw) return ''
  const match = raw.match(MD_IMAGE_RE)
  if (!match?.[1]) return ''
  return withOssImageResize(match[1], 480)
}

const typeIcon = (item: TimelineItem) => {
  if (item.type === 'bookmark') {
    const sub = item.bookmark_subtype
    if (sub === 'url') return 'mdi-web'
    if (sub === 'image') return 'mdi-image-outline'
    if (sub === 'note') return 'mdi-note-text-outline'
    if (sub === 'file') return 'mdi-file-outline'
    return 'mdi-bookmark-multiple-outline'
  }
  if (item.type === 'note') return 'mdi-note-text-outline'
  if (item.type === 'image') return 'mdi-image-outline'
  return 'mdi-file-outline'
}

const imageThumbSrc = (item: TimelineItem) => {
  return withOssImageResize(item.url, 480, item.public_url)
}

const bookmarkThumbSrc = (item: TimelineItem) => {
  if (!item.url?.trim() && !item.public_url?.trim()) return ''
  return withOssImageResize(item.url, 480, item.public_url)
}

const displayName = (item: TimelineItem) => {
  const raw = item.name || ''
  return raw.split('/').pop() || raw
}

const formatTime = (dateStr: string) => {
  const d = new Date(dateStr)
  return d.toLocaleTimeString('zh-CN', { hour: '2-digit', minute: '2-digit' })
}

const formatSize = formatFileSize

const fetchPage = async (pageIndex: number, filter: TimelineFilter): Promise<TimelineItem[]> => {
  return await server.timeline.query({ page: pageIndex, type: filter }) as TimelineItem[]
}

const loadInitial = async () => {
  const seq = ++fetchSeq
  const filter = activeFilter.value
  loading.value = true
  page.value = 0
  items.value = []
  hasMore.value = true

  try {
    const data = await fetchPage(0, filter)
    if (seq !== fetchSeq) return
    items.value = data
    hasMore.value = data.length >= PAGE_SIZE
    page.value = 1
  } catch (err: any) {
    if (seq !== fetchSeq) return
    console.error('加载时间线失败:', err)
    hasMore.value = false
    loadErrorText.value = err?.message || '加载失败'
    showLoadError.value = true
  } finally {
    if (seq === fetchSeq) {
      loading.value = false
    }
  }
}

const loadMore = async () => {
  if (!authenticated.value || !authReady.value) return
  if (loading.value || loadingMore.value || !hasMore.value) return

  const seq = fetchSeq
  const filter = activeFilter.value
  loadingMore.value = true
  try {
    const data = await fetchPage(page.value, filter)
    if (seq !== fetchSeq) return
    if (data.length === 0) {
      hasMore.value = false
    } else {
      items.value.push(...data)
      hasMore.value = data.length >= PAGE_SIZE
      page.value++
    }
  } catch (err: any) {
    if (seq !== fetchSeq) return
    console.error('加载更多失败:', err)
    loadErrorText.value = err?.message || '加载失败'
    showLoadError.value = true
  } finally {
    if (seq === fetchSeq) {
      loadingMore.value = false
    }
  }
}

const selectFilter = (filter: TimelineFilter) => {
  if (activeFilter.value === filter) return
  activeFilter.value = filter
  void loadInitial()
}

const handleCaptured = (payload: { kind: 'murmur' | 'note' | 'image' | 'bookmark' }) => {
  if (activeFilter.value !== 'all' && activeFilter.value !== payload.kind) {
    activeFilter.value = 'all'
  }
  void loadInitial()
}

const showImagePreview = ref(false)
const previewImageUrl = ref('')
const previewImageName = ref('')
const previewImageId = ref(0)
const previewImageSize = ref(0)
const previewImageDate = ref('')
const previewImageRemark = ref('')

const showFileDialog = ref(false)
const fileDialogId = ref(0)
const fileDialogName = ref('')
const fileDialogUrl = ref('')
const fileDialogSize = ref(0)
const fileDialogMimeType = ref('')

const resolveBookmarkImageUrl = (item: TimelineItem) => {
  return resolveAssetUrl(item.url, item.public_url)
}

const handleClick = async (item: TimelineItem) => {
  if (item.type === 'note') {
    router.push(`/note/${item.id}`)
    return
  }

  if (item.type === 'bookmark') {
    const sub = item.bookmark_subtype
    if (sub === 'note' && item.ref_id) {
      router.push(`/note/${item.ref_id}`)
      return
    }
    if (sub === 'image' && item.url) {
      previewImageUrl.value = resolveBookmarkImageUrl(item)
      previewImageName.value = displayName(item)
      previewImageId.value = item.ref_id ? Number(item.ref_id) : 0
      previewImageSize.value = 0
      previewImageDate.value = item.created_at
      previewImageRemark.value = ''
      showImagePreview.value = true
      return
    }
    if (sub === 'file' && (item.url || item.ref_id)) {
      fileDialogId.value = item.ref_id ? Number(item.ref_id) : 0
      fileDialogName.value = displayName(item)
      fileDialogUrl.value = item.url || ''
      fileDialogSize.value = 0
      fileDialogMimeType.value = ''
      showFileDialog.value = true
      return
    }
    router.push(`/bookmark/${item.id}`)
    return
  }

  if (item.type === 'image' && item.url) {
    previewImageUrl.value = resolveAssetUrl(item.url, item.public_url)
    previewImageName.value = displayName(item)
    previewImageId.value = Number(item.id)
    previewImageSize.value = item.size
    previewImageDate.value = item.created_at
    previewImageRemark.value = item.summary || ''
    showImagePreview.value = true
    return
  }

  if (item.type === 'file') {
    fileDialogId.value = Number(item.id)
    fileDialogName.value = displayName(item)
    fileDialogSize.value = item.size
    fileDialogMimeType.value = item.summary
    fileDialogUrl.value = item.public_url || ''
    showFileDialog.value = true
    return
  }
}

let scrollTimer: number | null = null

const handleScroll = () => {
  if (scrollTimer) window.clearTimeout(scrollTimer)

  scrollTimer = window.setTimeout(() => {
    if (!authenticated.value || !authReady.value) return
    if (loading.value || loadingMore.value || !hasMore.value) return

    const scrollTop = window.scrollY || document.documentElement.scrollTop
    const scrollHeight = document.documentElement.scrollHeight
    const clientHeight = window.innerHeight

    if (scrollTop + clientHeight >= scrollHeight - 200) {
      void loadMore()
    }
  }, 150)
}

watch(
  () => [authenticated.value, authReady.value] as const,
  ([auth, ready]) => {
    if (!ready) return
    if (!auth) {
      items.value = []
      page.value = 0
      hasMore.value = true
      loading.value = false
      loadingMore.value = false
      return
    }
    void loadInitial()
  },
  { immediate: true }
)

watch(() => mainStore.refreshTrigger, () => {
  if (authenticated.value && authReady.value) void loadInitial()
})

onMounted(() => {
  window.addEventListener('scroll', handleScroll, { passive: true })
})

onUnmounted(() => {
  window.removeEventListener('scroll', handleScroll)
  if (scrollTimer) window.clearTimeout(scrollTimer)
})
</script>

<style scoped>
.workbench-page {
  max-width: 1080px;
  padding-top: 8px;
  padding-bottom: 48px;
}

.workbench-grid {
  display: grid;
  grid-template-columns: minmax(0, 1fr) 300px;
  grid-template-areas:
    'capture aside'
    'timeline aside';
  gap: 16px 24px;
  align-items: start;
}

.workbench-grid.no-capture {
  grid-template-areas: 'timeline aside';
}

.workbench-capture {
  grid-area: capture;
  min-width: 0;
}

.workbench-aside {
  grid-area: aside;
  position: sticky;
  top: 76px;
  min-width: 0;
}

.workbench-timeline {
  grid-area: timeline;
  display: flex;
  flex-direction: column;
  gap: 12px;
  min-width: 0;
}

.filter-chips-scroll {
  display: flex;
  align-items: center;
  gap: 8px;
  flex-wrap: wrap;
}

.timeline-skeleton {
  display: flex;
  flex-direction: column;
  gap: 8px;
}

.skeleton-item {
  border-radius: 16px;
}

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  text-align: center;
  min-height: 240px;
  padding: 24px;
  border-radius: 16px;
  background: rgb(var(--v-theme-surface));
}

.date-label {
  font-size: 14px;
  font-weight: 700;
  color: rgb(var(--v-theme-on-surface-variant));
  padding: 6px 0 2px;
}

.timeline-group {
  display: flex;
  flex-direction: column;
  gap: 10px;
}

.timeline-entry {
  display: flex;
  gap: 14px;
  padding: 14px 16px;
  border-radius: 16px;
  background: rgb(var(--v-theme-surface));
  cursor: pointer;
  transition: background 0.15s;
}

.timeline-entry:hover {
  background: rgba(var(--v-theme-on-surface), 0.06);
}

.entry-icon {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 40px;
  height: 40px;
  border-radius: 12px;
  flex-shrink: 0;
}

.entry-icon--note {
  background: rgba(var(--v-theme-primary), 0.12);
  color: rgb(var(--v-theme-primary));
}

.entry-icon--image {
  background: rgba(76, 175, 80, 0.12);
  color: #4caf50;
}

.entry-icon--file {
  background: rgba(255, 152, 0, 0.12);
  color: #ff9800;
}

.entry-icon--bookmark {
  background: rgba(156, 39, 176, 0.12);
  color: #9c27b0;
}

.entry-body {
  flex: 1;
  min-width: 0;
  display: flex;
  flex-direction: column;
  gap: 6px;
}

.entry-header {
  display: flex;
  align-items: baseline;
  justify-content: space-between;
  gap: 12px;
}

.entry-name {
  font-size: 15px;
  font-weight: 600;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  min-width: 0;
}

.entry-time {
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface-variant));
  white-space: nowrap;
  flex-shrink: 0;
}

.entry-summary {
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface-variant));
  display: -webkit-box;
  -webkit-line-clamp: 2;
  -webkit-box-orient: vertical;
  overflow: hidden;
  line-height: 1.5;
}

.entry-thumb {
  border-radius: 10px;
  overflow: hidden;
  max-width: 280px;
}

.thumb-img {
  aspect-ratio: 16 / 10;
  border-radius: 10px;
}

.entry-meta {
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.timeline-loading,
.timeline-end {
  display: flex;
  align-items: center;
  justify-content: center;
  gap: 8px;
  padding: 20px 0;
}

.murmur-entry {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 12px;
  padding: 10px 16px;
  border-radius: 20px;
  background: rgba(var(--v-theme-primary), 0.08);
  cursor: pointer;
  transition: background 0.15s;
}

.murmur-entry:hover {
  background: rgba(var(--v-theme-primary), 0.14);
}

.murmur-content {
  display: flex;
  align-items: center;
  gap: 8px;
  min-width: 0;
}

.murmur-icon {
  flex-shrink: 0;
  color: rgb(var(--v-theme-primary));
}

.murmur-text {
  font-size: 15px;
  font-weight: 500;
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
  min-width: 0;
}

.murmur-time {
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
  white-space: nowrap;
  flex-shrink: 0;
}

@media (max-width: 1080px) {
  .workbench-page {
    max-width: 720px;
  }

  .workbench-grid {
    grid-template-columns: minmax(0, 1fr);
    grid-template-areas:
      'capture'
      'aside'
      'timeline';
    gap: 14px;
  }

  .workbench-grid.no-capture {
    grid-template-areas:
      'aside'
      'timeline';
  }

  .workbench-aside {
    position: static;
  }
}

@media (max-width: 760px) {
  .workbench-page {
    padding-bottom: calc(env(safe-area-inset-bottom, 0px) + 48px);
  }

  .timeline-entry {
    padding: 12px;
  }

  .entry-thumb {
    max-width: 100%;
  }
}
</style>
