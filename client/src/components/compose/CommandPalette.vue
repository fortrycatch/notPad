<template>
  <v-dialog
    v-model="dialogOpen"
    max-width="580"
    content-class="cmd-palette-dialog-content"
    transition="fade-transition"
    scrim-opacity="0.4"
    @after-enter="focusActiveInput"
  >
    <v-card class="cmd-card" rounded="xl" elevation="8">
      <!-- Mode: Search & Commands -->
      <template v-if="mode === 'search'">
        <div class="cmd-header">
          <v-icon size="20" class="cmd-search-icon" :color="searching ? 'primary' : undefined">
            mdi-magnify
          </v-icon>
          <input
            ref="searchInputRef"
            v-model="query"
            type="text"
            class="cmd-input"
            placeholder="搜索或输入指令…"
            autocomplete="off"
            spellcheck="false"
            autofocus
          />
          <v-progress-circular
            v-if="searching"
            indeterminate
            size="16"
            width="2"
            color="primary"
            class="mr-1 flex-shrink-0"
          />
          <v-btn
            v-if="query"
            icon="mdi-close-circle"
            variant="text"
            size="x-small"
            @click="clearQuery"
          />
        </div>

        <v-divider />

        <!-- Result scope filter chips -->
        <div v-if="trimmedQuery" class="cmd-filter-bar">
          <button
            v-for="tab in filterTabs"
            :key="tab.value"
            type="button"
            class="cmd-filter-chip"
            :class="{ 'is-active': resultFilter === tab.value }"
            @click="selectFilter(tab.value)"
          >
            <span>{{ tab.label }}</span>
            <span v-if="tab.count > 0" class="cmd-filter-count">{{ tab.count }}</span>
          </button>
        </div>

        <div ref="listRef" class="cmd-body">
          <template v-if="groupedSections.length > 0">
            <div v-for="section in groupedSections" :key="section.key" class="cmd-section">
              <div class="cmd-section-title">{{ section.title }}</div>
              <div
                v-for="entry in section.entries"
                :key="entry.key"
                :data-cmd-idx="entry.flatIndex"
                class="cmd-item"
                :class="{ 'is-active': activeIndex === entry.flatIndex }"
                @mouseenter="activeIndex = entry.flatIndex"
                @click="executeEntry(entry)"
              >
                <div class="cmd-item-leading">
                  <img
                    v-if="entry.thumbUrl"
                    :src="entry.thumbUrl"
                    :alt="entry.title"
                    class="cmd-item-thumb"
                  />
                  <v-avatar v-else-if="entry.avatarUrl" size="26" rounded="lg">
                    <v-img :src="entry.avatarUrl" cover />
                  </v-avatar>
                  <v-icon
                    v-else
                    size="18"
                    :color="entry.dotColor || undefined"
                    :class="entry.iconTone ? `tone-${entry.iconTone}` : 'tone-neutral'"
                  >
                    {{ entry.icon }}
                  </v-icon>
                </div>

                <div class="cmd-item-content">
                  <div
                    class="cmd-item-title"
                    :class="{ 'text-decoration-line-through text-medium-emphasis': entry.strike }"
                  >
                    {{ entry.title }}
                  </div>
                  <div v-if="entry.subtitle" class="cmd-item-subtitle">
                    {{ entry.subtitle }}
                  </div>
                </div>

                <div class="cmd-item-trailing">
                  <v-btn
                    v-if="entry.locateFolderId !== undefined"
                    icon="mdi-folder-open-outline"
                    variant="text"
                    size="x-small"
                    title="打开所在目录"
                    @click.stop="locateFileFolder(entry.locateFolderId)"
                  />
                  <span v-if="entry.meta" class="cmd-item-meta" :class="entry.metaTone ? `meta-${entry.metaTone}` : ''">
                    {{ entry.meta }}
                  </span>
                </div>
              </div>
            </div>
          </template>

          <div v-else-if="trimmedQuery && !searching" class="cmd-empty">
            <span class="text-body-2 text-medium-emphasis">无匹配结果</span>
          </div>
        </div>
      </template>

      <!-- Sub-mode: Quick Murmur -->
      <template v-else-if="mode === 'murmur'">
        <div class="cmd-sub-header">
          <v-btn icon="mdi-arrow-left" variant="text" size="small" @click="backToSearch" />
          <span class="text-subtitle-1 font-weight-medium ml-1">速记</span>
        </div>
        <v-divider />
        <div class="cmd-sub-body">
          <v-text-field
            ref="murmurInputRef"
            v-model="murmurTitle"
            label="标题"
            variant="outlined"
            density="comfortable"
            hide-details
            autofocus
            @keydown.enter="handleMurmurTitleEnter"
          />
          <v-textarea
            v-model="murmurContent"
            label="内容（可选）"
            variant="outlined"
            density="comfortable"
            rows="3"
            hide-details
            @keydown.ctrl.enter.prevent="submitMurmur"
            @keydown.meta.enter.prevent="submitMurmur"
          />
          <div v-if="noteTags.length > 0" class="d-flex flex-wrap ga-1">
            <v-chip
              v-for="tag in noteTags"
              :key="tag.id"
              size="small"
              :color="murmurTagIds.includes(tag.id) ? 'primary' : undefined"
              :variant="murmurTagIds.includes(tag.id) ? 'elevated' : 'outlined'"
              @click="toggleMurmurTag(tag.id)"
            >
              {{ tag.name }}
            </v-chip>
          </div>
        </div>
        <v-divider />
        <div class="cmd-sub-actions">
          <v-btn variant="text" @click="backToSearch">返回</v-btn>
          <v-spacer />
          <v-btn
            color="primary"
            :loading="murmurSaving"
            :disabled="!murmurTitle.trim()"
            @click="submitMurmur"
          >
            发布
          </v-btn>
        </div>
      </template>

      <!-- Sub-mode: Quick Bookmark -->
      <template v-else-if="mode === 'bookmark'">
        <div class="cmd-sub-header">
          <v-btn icon="mdi-arrow-left" variant="text" size="small" @click="backToSearch" />
          <span class="text-subtitle-1 font-weight-medium ml-1">存书签</span>
        </div>
        <v-divider />
        <div class="cmd-sub-body">
          <v-text-field
            ref="bmInputRef"
            v-model="bmForm.url"
            label="URL"
            placeholder="https://..."
            variant="outlined"
            density="comfortable"
            hide-details
            autofocus
          />
          <div class="d-flex align-center ga-2">
            <v-switch
              v-model="bmAutoFetch"
              label="自动抓取摘要"
              color="primary"
              density="compact"
              inset
              hide-details
            />
            <v-spacer />
            <v-progress-circular v-if="bmFetching" indeterminate size="16" width="2" color="primary" />
            <v-btn
              v-else-if="!bmAutoFetch"
              size="small"
              variant="tonal"
              :disabled="!isHttpUrl(bmForm.url)"
              @click="fetchBookmarkMeta"
            >
              抓取
            </v-btn>
          </div>
          <v-text-field
            v-model="bmForm.title"
            label="标题"
            variant="outlined"
            density="comfortable"
            hide-details
          />
          <v-textarea
            v-model="bmForm.description"
            label="描述（可选）"
            variant="outlined"
            density="comfortable"
            rows="2"
            hide-details
          />
        </div>
        <v-divider />
        <div class="cmd-sub-actions">
          <v-btn variant="text" @click="backToSearch">返回</v-btn>
          <v-spacer />
          <v-btn
            color="primary"
            :loading="bmSaving"
            :disabled="!isHttpUrl(bmForm.url)"
            @click="submitQuickBookmark"
          >
            保存
          </v-btn>
        </div>
      </template>
    </v-card>
  </v-dialog>

  <ImagePreviewDialog
    v-model="showImagePreview"
    :image-url="previewImageUrl"
    :image-name="previewImageName"
    :image-id="previewImageId"
    :image-size="previewImageSize"
    :image-date="previewImageDate"
    :image-remark="previewImageRemark"
    @renamed="mainStore.triggerRefresh()"
    @remark-updated="mainStore.triggerRefresh()"
    @deleted="mainStore.triggerRefresh()"
  />

  <FileDownloadDialog
    v-model="showFileDialog"
    :file-id="fileDialogId"
    :file-name="fileDialogName"
    :file-url="fileDialogUrl"
    :file-size="fileDialogSize"
    :mime-type="fileDialogMimeType"
  />

  <v-snackbar v-model="snack.show" :color="snack.color" :timeout="2400" location="top">
    {{ snack.text }}
  </v-snackbar>
</template>

<script setup lang="ts">
import { computed, nextTick, onMounted, onUnmounted, reactive, ref, watch } from 'vue'
import { useRouter } from 'vue-router'
import { useMainStore } from '../../store/mainStore'
import { server } from '../../server'
import ImagePreviewDialog from './ImagePreviewDialog.vue'
import FileDownloadDialog from './FileDownloadDialog.vue'
import { formatFileSize, formatDate, getFileIcon } from '../../utils/format'
import { resolveAssetUrl, withOssImageResize } from '../../utils/assetUrl'

type PaletteMode = 'search' | 'murmur' | 'bookmark'
type ResultFilter = 'all' | 'note' | 'bookmark' | 'file' | 'image' | 'todo'

interface SearchNote {
  id: string
  title: string
  summary: string
  is_murmur: boolean
  created_at: string | Date
  updated_at: string | Date
}

interface SearchBookmark {
  id: number
  type: 'url' | 'image' | 'note' | 'file'
  title: string
  description: string
  url: string
  public_url?: string | null
  ref_id: string | null
  created_at: string | Date
}

interface SearchFile {
  id: number
  name: string
  oss_key: string
  size: number
  mime_type: string
  folder_id: string | null
  folder_name: string | null
  public_url: string
  created_at: string | Date
}

interface SearchImage {
  id: number
  name: string
  url: string
  public_url: string
  size: number
  remark: string
  created_at: string | Date
}

interface SearchTodo {
  id: string
  list_id: string
  list_name: string
  list_color: string
  title: string
  description: string
  done: number
  color: string | null
  updated_at: string | Date
}

interface PaletteEntry {
  key: string
  title: string
  subtitle?: string
  icon: string
  iconTone?: 'primary' | 'image' | 'file' | 'bookmark' | 'neutral'
  dotColor?: string
  thumbUrl?: string
  avatarUrl?: string
  meta?: string
  metaTone?: 'primary' | 'success'
  strike?: boolean
  locateFolderId?: string | null
  action: () => void | Promise<void>
}

interface IndexedEntry extends PaletteEntry {
  flatIndex: number
}

interface PaletteSection {
  key: string
  title: string
  entries: IndexedEntry[]
}

const router = useRouter()
const mainStore = useMainStore()

const dialogOpen = computed({
  get: () => mainStore.commandPaletteOpen,
  set: (v: boolean) => {
    if (v) mainStore.openCommandPalette()
    else mainStore.closeCommandPalette()
  },
})

const canWrite = computed(() => mainStore.canWriteWorkspace)

const mode = ref<PaletteMode>('search')
const query = ref('')
const trimmedQuery = computed(() => query.value.trim())
const resultFilter = ref<ResultFilter>('all')
const activeIndex = ref(0)
const searching = ref(false)
const searchInputRef = ref<HTMLInputElement | null>(null)
const listRef = ref<HTMLElement | null>(null)

const results = reactive({
  notes: [] as SearchNote[],
  bookmarks: [] as SearchBookmark[],
  files: [] as SearchFile[],
  images: [] as SearchImage[],
  todos: [] as SearchTodo[],
})

const snack = reactive({ show: false, text: '', color: 'success' })
function toast(text: string, color = 'success') {
  snack.text = text
  snack.color = color
  snack.show = true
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

const murmurTitle = ref('')
const murmurContent = ref('')
const murmurTagIds = ref<number[]>([])
const murmurSaving = ref(false)
const noteTags = ref<Array<{ id: number; name: string }>>([])
const noteTagsLoadedForScope = ref<string | null>(null)

const bmForm = reactive({ url: '', title: '', description: '' })
const bmContent = ref('')
const bmAutoFetch = ref(true)
const bmFetching = ref(false)
const bmSaving = ref(false)
let bmFetchTimer: number | null = null

let searchTimer: number | null = null
let searchSeq = 0

function isHttpUrl(raw: string): boolean {
  try {
    const u = new URL(raw.trim())
    return u.protocol === 'http:' || u.protocol === 'https:'
  } catch {
    return false
  }
}

function fallbackTitleFromUrl(raw: string): string {
  try {
    const u = new URL(raw.trim())
    const path = u.pathname && u.pathname !== '/' ? u.pathname.slice(0, 60) : ''
    return `${u.hostname}${path}`
  } catch {
    return raw.trim().slice(0, 120)
  }
}

function stripMarkdownPreview(raw: string): string {
  return raw
    .replace(/```notecard[\s\S]*?```/g, '[卡片]')
    .replace(/!\[[^\]]*\]\([^)]+\)/g, '[图片]')
    .replace(/[#>*_`~-]/g, ' ')
    .replace(/\s+/g, ' ')
    .trim()
}

function baseName(name: string): string {
  return name.split('/').pop() || name
}

function focusActiveInput() {
  requestAnimationFrame(() => {
    if (mode.value === 'search') {
      searchInputRef.value?.focus()
    }
  })
}

function clearResults() {
  results.notes = []
  results.bookmarks = []
  results.files = []
  results.images = []
  results.todos = []
}

function clearQuery() {
  query.value = ''
  resultFilter.value = 'all'
  clearResults()
  focusActiveInput()
}

function selectFilter(val: ResultFilter) {
  resultFilter.value = val
  focusActiveInput()
}

function closePalette() {
  dialogOpen.value = false
}

function backToSearch() {
  mode.value = 'search'
  nextTick(focusActiveInput)
}

async function ensureNoteTagsLoaded() {
  const scope = mainStore.activeGroupId ?? '__personal'
  if (noteTagsLoadedForScope.value === scope) return
  try {
    noteTags.value = (await server.notepad.listTags.query()) as Array<{ id: number; name: string }>
    noteTagsLoadedForScope.value = scope
  } catch {
    noteTags.value = []
  }
}

function enterMurmurMode(initialTitle = '') {
  if (!canWrite.value) return
  murmurTitle.value = initialTitle
  murmurContent.value = ''
  murmurTagIds.value = []
  mode.value = 'murmur'
  void ensureNoteTagsLoaded()
}

function toggleMurmurTag(id: number) {
  const idx = murmurTagIds.value.indexOf(id)
  if (idx >= 0) murmurTagIds.value.splice(idx, 1)
  else murmurTagIds.value.push(id)
}

function handleMurmurTitleEnter(e: KeyboardEvent) {
  if (e.isComposing || e.keyCode === 229) return
  e.preventDefault()
  void submitMurmur()
}

async function submitMurmur() {
  const title = murmurTitle.value.trim()
  if (!title || murmurSaving.value) return
  murmurSaving.value = true
  try {
    const created = (await server.notepad.createNote.mutate({
      title,
      content: murmurContent.value.trim(),
    })) as { id: string } | null
    if (created?.id && murmurTagIds.value.length > 0) {
      await Promise.all(
        murmurTagIds.value.map((tagId) =>
          server.notepad.addTagToNote.mutate({ note_id: created.id, tag_id: tagId })
        )
      )
    }
    mainStore.triggerRefresh()
    closePalette()
    toast('已发布')
  } catch (err: any) {
    toast(err?.message || '发布失败', 'error')
  } finally {
    murmurSaving.value = false
  }
}

function enterBookmarkMode(initialUrl = '') {
  if (!canWrite.value) return
  bmForm.url = initialUrl
  bmForm.title = ''
  bmForm.description = ''
  bmContent.value = ''
  mode.value = 'bookmark'
}

async function fetchBookmarkMeta() {
  if (!isHttpUrl(bmForm.url) || bmFetching.value) return
  bmFetching.value = true
  try {
    const res = await server.bookmark.fetchUrl.query({ url: bmForm.url.trim() })
    if (res.title) bmForm.title = res.title
    if (res.description) bmForm.description = res.description
    bmContent.value = res.content || ''
  } catch (err: any) {
    toast(err?.message || '抓取失败', 'warning')
  } finally {
    bmFetching.value = false
  }
}

async function submitQuickBookmark() {
  const url = bmForm.url.trim()
  if (!isHttpUrl(url) || bmSaving.value) return
  bmSaving.value = true
  try {
    const title = bmForm.title.trim() || fallbackTitleFromUrl(url)
    await server.bookmark.add.mutate({
      type: 'url',
      title,
      description: bmForm.description.trim(),
      content: bmContent.value || undefined,
      url,
    })
    mainStore.triggerRefresh()
    closePalette()
    toast('已保存')
  } catch (err: any) {
    toast(err?.message || '保存失败', 'error')
  } finally {
    bmSaving.value = false
  }
}

async function oneClickSaveUrlAsBookmark(url: string) {
  if (!canWrite.value || !isHttpUrl(url)) return
  closePalette()
  let title = fallbackTitleFromUrl(url)
  let description = ''
  let content: string | undefined

  try {
    const res = await server.bookmark.fetchUrl.query({ url })
    if (res.title) title = res.title
    if (res.description) description = res.description
    if (res.content) content = res.content
  } catch { /* fallback to URL title */ }

  try {
    await server.bookmark.add.mutate({
      type: 'url',
      title,
      description,
      content,
      url,
    })
    mainStore.triggerRefresh()
    toast('已保存书签')
  } catch (err: any) {
    toast(err?.message || '保存失败', 'error')
  }
}

async function quickPublishMurmurDirect(text: string) {
  if (!canWrite.value || !text.trim()) return
  try {
    await server.notepad.createNote.mutate({
      title: text.trim().slice(0, 250),
      content: text.trim().length > 250 ? text.trim() : '',
    })
    mainStore.triggerRefresh()
    closePalette()
    toast('已发布')
  } catch (err: any) {
    toast(err?.message || '发布失败', 'error')
  }
}

function locateFileFolder(folderId: string | null) {
  closePalette()
  router.push(folderId ? { path: '/file', query: { folder: folderId } } : '/file')
}

function openImageItem(img: SearchImage) {
  previewImageUrl.value = resolveAssetUrl(img.url, img.public_url)
  previewImageName.value = baseName(img.name)
  previewImageId.value = img.id
  previewImageSize.value = img.size
  previewImageDate.value = typeof img.created_at === 'string' ? img.created_at : new Date(img.created_at).toISOString()
  previewImageRemark.value = img.remark || ''
  closePalette()
  showImagePreview.value = true
}

function openFileItem(file: SearchFile) {
  fileDialogId.value = file.id
  fileDialogName.value = file.name
  fileDialogUrl.value = file.public_url || ''
  fileDialogSize.value = file.size
  fileDialogMimeType.value = file.mime_type || ''
  closePalette()
  showFileDialog.value = true
}

function openBookmarkItem(bm: SearchBookmark) {
  closePalette()
  if (bm.type === 'note' && bm.ref_id) {
    router.push(`/note/${bm.ref_id}`)
    return
  }
  if (bm.type === 'image' && (bm.url || bm.public_url)) {
    previewImageUrl.value = resolveAssetUrl(bm.url, bm.public_url)
    previewImageName.value = bm.title
    previewImageId.value = bm.ref_id ? Number(bm.ref_id) : 0
    previewImageSize.value = 0
    previewImageDate.value = typeof bm.created_at === 'string' ? bm.created_at : new Date(bm.created_at).toISOString()
    previewImageRemark.value = ''
    showImagePreview.value = true
    return
  }
  if (bm.type === 'file' && (bm.url || bm.ref_id)) {
    fileDialogId.value = bm.ref_id ? Number(bm.ref_id) : 0
    fileDialogName.value = bm.title
    fileDialogUrl.value = bm.url || ''
    fileDialogSize.value = 0
    fileDialogMimeType.value = ''
    showFileDialog.value = true
    return
  }
  router.push(`/bookmark/${bm.id}`)
}

function bookmarkIcon(type: SearchBookmark['type']): string {
  if (type === 'url') return 'mdi-web'
  if (type === 'image') return 'mdi-image-outline'
  if (type === 'note') return 'mdi-note-text-outline'
  if (type === 'file') return 'mdi-file-outline'
  return 'mdi-bookmark-outline'
}

interface CommandDef {
  key: string
  title: string
  icon: string
  keywords: string
  requiresWrite?: boolean
  action: () => void | Promise<void>
}

const commandDefs = computed<CommandDef[]>(() => [
  {
    key: 'cmd-murmur',
    title: '写速记',
    icon: 'mdi-flash-outline',
    keywords: '速记 闪念 murmur quick note suji',
    requiresWrite: true,
    action: () => enterMurmurMode(),
  },
  {
    key: 'cmd-new-note',
    title: '新建笔记',
    icon: 'mdi-note-plus-outline',
    keywords: '新建 笔记 create note biji',
    requiresWrite: true,
    action: () => {
      closePalette()
      router.push('/note/create')
    },
  },
  {
    key: 'cmd-add-bookmark',
    title: '存书签',
    icon: 'mdi-bookmark-plus-outline',
    keywords: '书签 收藏 链接 bookmark url shuqian',
    requiresWrite: true,
    action: () => enterBookmarkMode(),
  },
  {
    key: 'cmd-upload-image',
    title: '上传图片',
    icon: 'mdi-image-plus-outline',
    keywords: '上传 图片 图床 upload image',
    requiresWrite: true,
    action: () => {
      closePalette()
      router.push({ path: '/image', query: { action: 'upload' } })
    },
  },
  {
    key: 'cmd-upload-file',
    title: '上传文件',
    icon: 'mdi-file-upload-outline',
    keywords: '上传 文件 网盘 upload file',
    requiresWrite: true,
    action: () => {
      closePalette()
      router.push({ path: '/file', query: { action: 'upload' } })
    },
  },
  {
    key: 'cmd-toggle-theme',
    title: mainStore.darkMode ? '切换浅色模式' : '切换暗黑模式',
    icon: mainStore.darkMode ? 'mdi-white-balance-sunny' : 'mdi-weather-night',
    keywords: '主题 暗黑 浅色 深色 dark light theme',
    action: () => {
      mainStore.toggleDarkMode()
      closePalette()
    },
  },
])

const navDefs = computed(() => {
  const items = [
    { key: 'nav-home', title: '首页', icon: 'mdi-home-outline', path: '/', keywords: '首页 时间线 home index' },
    { key: 'nav-notes', title: '笔记', icon: 'mdi-note-text-outline', path: '/notes', keywords: '笔记 notes' },
    { key: 'nav-image', title: '图床', icon: 'mdi-image-multiple-outline', path: '/image', keywords: '图床 图片 image' },
    { key: 'nav-file', title: '网盘', icon: 'mdi-folder-multiple-outline', path: '/file', keywords: '网盘 文件 file drive' },
    { key: 'nav-bookmark', title: '书签', icon: 'mdi-bookmark-multiple-outline', path: '/bookmark', keywords: '书签 bookmark' },
    { key: 'nav-todo', title: '待办', icon: 'mdi-checkbox-marked-circle-outline', path: '/todo', keywords: '待办 todo task' },
  ]
  if (mainStore.isGroupContext) {
    items.push({ key: 'nav-chat', title: '群聊', icon: 'mdi-forum-outline', path: '/group/chat', keywords: '群聊 chat' })
  }
  items.push(
    { key: 'nav-group', title: '群组', icon: 'mdi-account-group-outline', path: '/group', keywords: '群组 group' },
    { key: 'nav-account', title: '账户', icon: 'mdi-account-outline', path: '/account', keywords: '账户 account' },
    { key: 'nav-setting', title: '设置', icon: 'mdi-cog-outline', path: '/setting', keywords: '设置 setting' },
  )
  return items
})

const filterTabs = computed(() => {
  const total =
    results.notes.length +
    results.bookmarks.length +
    results.files.length +
    results.images.length +
    results.todos.length
  return [
    { value: 'all' as ResultFilter, label: '全部', count: total },
    { value: 'note' as ResultFilter, label: '笔记', count: results.notes.length },
    { value: 'bookmark' as ResultFilter, label: '书签', count: results.bookmarks.length },
    { value: 'file' as ResultFilter, label: '文件', count: results.files.length },
    { value: 'image' as ResultFilter, label: '图片', count: results.images.length },
    { value: 'todo' as ResultFilter, label: '待办', count: results.todos.length },
  ]
})

function matchesQuery(text: string, q: string): boolean {
  if (!q) return true
  return text.toLowerCase().includes(q.toLowerCase())
}

const rawSections = computed<Array<{ key: string; title: string; entries: PaletteEntry[] }>>(() => {
  const q = trimmedQuery.value
  const sections: Array<{ key: string; title: string; entries: PaletteEntry[] }> = []

  if (q && canWrite.value && isHttpUrl(q)) {
    sections.push({
      key: 'smart-url',
      title: '链接',
      entries: [
        {
          key: 'smart-save-bookmark',
          title: '存为书签',
          subtitle: q,
          icon: 'mdi-bookmark-plus-outline',
          iconTone: 'bookmark',
          action: () => oneClickSaveUrlAsBookmark(q),
        },
      ],
    })
  }

  if (q) {
    const f = resultFilter.value

    if ((f === 'all' || f === 'note') && results.notes.length > 0) {
      sections.push({
        key: 'res-notes',
        title: '笔记',
        entries: results.notes.map((n) => ({
          key: `note-${n.id}`,
          title: n.title || '未命名笔记',
          subtitle: n.is_murmur ? undefined : (stripMarkdownPreview(n.summary) || undefined),
          icon: n.is_murmur ? 'mdi-flash-outline' : 'mdi-note-text-outline',
          iconTone: 'primary',
          meta: n.is_murmur ? '闪念' : formatDate(n.updated_at),
          action: () => {
            closePalette()
            router.push(`/note/${n.id}`)
          },
        })),
      })
    }

    if ((f === 'all' || f === 'bookmark') && results.bookmarks.length > 0) {
      sections.push({
        key: 'res-bookmarks',
        title: '书签',
        entries: results.bookmarks.map((bm) => ({
          key: `bm-${bm.id}`,
          title: bm.title || '未命名书签',
          subtitle: bm.description || bm.url || undefined,
          icon: bookmarkIcon(bm.type),
          iconTone: 'bookmark',
          thumbUrl: bm.type === 'image' && (bm.url || bm.public_url) ? withOssImageResize(bm.url, 80, bm.public_url) : undefined,
          action: () => openBookmarkItem(bm),
        })),
      })
    }

    if ((f === 'all' || f === 'file') && results.files.length > 0) {
      sections.push({
        key: 'res-files',
        title: '文件',
        entries: results.files.map((file) => ({
          key: `file-${file.id}`,
          title: file.name,
          subtitle: file.folder_name || '根目录',
          icon: getFileIcon(file.mime_type),
          iconTone: 'file',
          meta: formatFileSize(file.size),
          locateFolderId: file.folder_id,
          action: () => openFileItem(file),
        })),
      })
    }

    if ((f === 'all' || f === 'image') && results.images.length > 0) {
      sections.push({
        key: 'res-images',
        title: '图片',
        entries: results.images.map((img) => ({
          key: `img-${img.id}`,
          title: baseName(img.name),
          subtitle: img.remark || undefined,
          icon: 'mdi-image-outline',
          iconTone: 'image',
          thumbUrl: withOssImageResize(img.url, 80, img.public_url),
          meta: formatFileSize(img.size),
          action: () => openImageItem(img),
        })),
      })
    }

    if ((f === 'all' || f === 'todo') && results.todos.length > 0) {
      sections.push({
        key: 'res-todos',
        title: '待办',
        entries: results.todos.map((todo) => ({
          key: `todo-${todo.id}`,
          title: todo.title,
          subtitle: todo.list_name,
          icon: todo.done ? 'mdi-check-circle' : 'mdi-circle-outline',
          dotColor: todo.color || todo.list_color || undefined,
          strike: !!todo.done,
          meta: todo.done ? '已完成' : undefined,
          metaTone: todo.done ? 'success' : undefined,
          action: () => {
            closePalette()
            router.push({ path: '/todo', query: { list: todo.list_id, item: todo.id } })
          },
        })),
      })
    }
  }

  if (!q || resultFilter.value === 'all') {
    const matchedCommands = commandDefs.value
      .filter((cmd) => !cmd.requiresWrite || canWrite.value)
      .filter((cmd) => matchesQuery(`${cmd.title} ${cmd.keywords}`, q))
      .map<PaletteEntry>((cmd) => ({
        key: cmd.key,
        title: cmd.title,
        icon: cmd.icon,
        iconTone: 'primary',
        action: cmd.action,
      }))

    if (matchedCommands.length > 0) {
      sections.push({
        key: 'commands',
        title: '快捷操作',
        entries: matchedCommands,
      })
    }
  }

  if ((!q || resultFilter.value === 'all') && mainStore.groups.length > 0) {
    const wsEntries: PaletteEntry[] = []
    if (matchesQuery('个人空间 personal workspace 切换空间', q)) {
      wsEntries.push({
        key: 'ws-personal',
        title: '个人空间',
        icon: 'mdi-account-outline',
        iconTone: 'primary',
        avatarUrl: mainStore.userAvatar ? withOssImageResize(mainStore.userAvatar, 80) : undefined,
        meta: !mainStore.activeGroupId ? '当前' : undefined,
        metaTone: !mainStore.activeGroupId ? 'primary' : undefined,
        action: () => {
          mainStore.switchGroup(null)
          closePalette()
        },
      })
    }

    for (const g of mainStore.groups) {
      if (matchesQuery(`${g.name} 群组 workspace 切换空间`, q)) {
        const isCurrent = mainStore.activeGroupId === g.id
        wsEntries.push({
          key: `ws-group-${g.id}`,
          title: g.name,
          icon: 'mdi-account-group-outline',
          iconTone: 'neutral',
          avatarUrl: g.avatar ? withOssImageResize(g.avatar, 80) : undefined,
          meta: isCurrent ? '当前' : undefined,
          metaTone: isCurrent ? 'primary' : undefined,
          action: () => {
            mainStore.switchGroup(g.id)
            closePalette()
          },
        })
      }
    }

    if (wsEntries.length > 0) {
      sections.push({
        key: 'workspaces',
        title: '切换空间',
        entries: wsEntries,
      })
    }
  }

  if (!q || resultFilter.value === 'all') {
    const matchedNavs = navDefs.value
      .filter((nav) => matchesQuery(`${nav.title} ${nav.keywords}`, q))
      .map<PaletteEntry>((nav) => ({
        key: nav.key,
        title: nav.title,
        icon: nav.icon,
        iconTone: 'neutral',
        action: () => {
          closePalette()
          router.push(nav.path)
        },
      }))

    if (matchedNavs.length > 0) {
      sections.push({
        key: 'navigation',
        title: '页面',
        entries: matchedNavs,
      })
    }
  }

  if (q && canWrite.value && !isHttpUrl(q) && resultFilter.value === 'all') {
    sections.push({
      key: 'quick-capture-fallback',
      title: '速记',
      entries: [
        {
          key: 'quick-murmur-direct',
          title: `发布闪念：${q.length > 48 ? `${q.slice(0, 48)}…` : q}`,
          icon: 'mdi-flash-outline',
          iconTone: 'primary',
          action: () => quickPublishMurmurDirect(q),
        },
      ],
    })
  }

  return sections
})

const groupedSections = computed<PaletteSection[]>(() => {
  let idx = 0
  return rawSections.value.map((sec) => ({
    key: sec.key,
    title: sec.title,
    entries: sec.entries.map((entry) => ({
      ...entry,
      flatIndex: idx++,
    })),
  }))
})

const flatEntries = computed<IndexedEntry[]>(() =>
  groupedSections.value.flatMap((sec) => sec.entries)
)

function executeEntry(entry: PaletteEntry) {
  void entry.action()
}

function scrollActiveIntoView() {
  nextTick(() => {
    const container = listRef.value
    if (!container) return
    const activeEl = container.querySelector<HTMLElement>(`[data-cmd-idx="${activeIndex.value}"]`)
    activeEl?.scrollIntoView({ block: 'nearest' })
  })
}

async function runGlobalSearch(q: string) {
  const seq = ++searchSeq
  searching.value = true
  try {
    const res = await server.globalSearch.query({ query: q, limitPerType: 6 })
    if (seq !== searchSeq) return
    results.notes = res.notes as SearchNote[]
    results.bookmarks = res.bookmarks as SearchBookmark[]
    results.files = res.files as SearchFile[]
    results.images = res.images as SearchImage[]
    results.todos = res.todos as SearchTodo[]
  } catch (err) {
    if (seq !== searchSeq) return
    console.error('全局搜索失败:', err)
  } finally {
    if (seq === searchSeq) {
      searching.value = false
    }
  }
}

watch(trimmedQuery, (q) => {
  if (searchTimer) {
    clearTimeout(searchTimer)
    searchTimer = null
  }
  activeIndex.value = 0
  if (!q) {
    searchSeq++
    searching.value = false
    resultFilter.value = 'all'
    clearResults()
    return
  }
  searchTimer = window.setTimeout(() => {
    void runGlobalSearch(q)
  }, 220)
})

watch(resultFilter, () => {
  activeIndex.value = 0
})

watch(
  () => flatEntries.value.length,
  (len) => {
    if (activeIndex.value >= len) {
      activeIndex.value = Math.max(0, len - 1)
    }
  }
)

watch(dialogOpen, (open) => {
  if (open) {
    mode.value = 'search'
    query.value = ''
    resultFilter.value = 'all'
    activeIndex.value = 0
    clearResults()
    nextTick(focusActiveInput)
  } else {
    if (searchTimer) clearTimeout(searchTimer)
    if (bmFetchTimer) clearTimeout(bmFetchTimer)
  }
})

watch(
  () => bmForm.url,
  (val) => {
    if (bmFetchTimer) clearTimeout(bmFetchTimer)
    if (mode.value !== 'bookmark' || !bmAutoFetch.value || !isHttpUrl(val)) return
    bmFetchTimer = window.setTimeout(() => {
      void fetchBookmarkMeta()
    }, 500)
  }
)

watch(
  () => mainStore.activeGroupId,
  () => {
    noteTagsLoadedForScope.value = null
    clearResults()
  }
)

function handleGlobalKeydown(e: KeyboardEvent) {
  if (!mainStore.authenticated) return

  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === 'k') {
    e.preventDefault()
    mainStore.toggleCommandPalette()
    return
  }

  if (!dialogOpen.value) return

  if (e.key === 'Escape' && mode.value !== 'search') {
    e.preventDefault()
    e.stopPropagation()
    e.stopImmediatePropagation()
    backToSearch()
    return
  }

  if (mode.value !== 'search' || e.isComposing || e.keyCode === 229) return

  const total = flatEntries.value.length
  if (e.key === 'ArrowDown') {
    e.preventDefault()
    if (total > 0) {
      activeIndex.value = (activeIndex.value + 1) % total
      scrollActiveIntoView()
    }
  } else if (e.key === 'ArrowUp') {
    e.preventDefault()
    if (total > 0) {
      activeIndex.value = (activeIndex.value - 1 + total) % total
      scrollActiveIntoView()
    }
  } else if (e.key === 'Enter') {
    const entry = flatEntries.value[activeIndex.value]
    if (entry) {
      e.preventDefault()
      executeEntry(entry)
    }
  }
}

onMounted(() => {
  window.addEventListener('keydown', handleGlobalKeydown, true)
})

onUnmounted(() => {
  window.removeEventListener('keydown', handleGlobalKeydown, true)
  if (searchTimer) clearTimeout(searchTimer)
  if (bmFetchTimer) clearTimeout(bmFetchTimer)
})
</script>

<style scoped>
.cmd-card {
  overflow: hidden;
  background: rgb(var(--v-theme-surface));
}

.cmd-header {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 12px 16px;
}

.cmd-search-icon {
  flex-shrink: 0;
  color: rgb(var(--v-theme-on-surface-variant));
}

.cmd-input {
  flex: 1;
  min-width: 0;
  border: none;
  outline: none;
  background: transparent;
  font-size: 15px;
  color: rgb(var(--v-theme-on-surface));
  line-height: 1.5;
}

.cmd-input::placeholder {
  color: rgba(var(--v-theme-on-surface), 0.45);
}

.cmd-filter-bar {
  display: flex;
  align-items: center;
  gap: 6px;
  padding: 8px 14px;
  overflow-x: auto;
  border-bottom: 1px solid rgba(var(--v-theme-on-surface), 0.06);
  scrollbar-width: none;
}

.cmd-filter-bar::-webkit-scrollbar {
  display: none;
}

.cmd-filter-chip {
  display: inline-flex;
  align-items: center;
  gap: 4px;
  padding: 3px 10px;
  border-radius: 999px;
  border: none;
  background: rgba(var(--v-theme-on-surface), 0.06);
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 12px;
  cursor: pointer;
  white-space: nowrap;
}

.cmd-filter-chip.is-active {
  background: rgba(var(--v-theme-primary), 0.16);
  color: rgb(var(--v-theme-primary));
  font-weight: 600;
}

.cmd-filter-count {
  font-size: 11px;
  opacity: 0.8;
}

.cmd-body {
  max-height: min(60vh, 440px);
  overflow-y: auto;
  padding: 6px 8px 10px;
}

.cmd-section + .cmd-section {
  margin-top: 6px;
}

.cmd-section-title {
  padding: 6px 10px 3px;
  font-size: 11px;
  font-weight: 600;
  color: rgb(var(--v-theme-on-surface-variant));
}

.cmd-item {
  display: flex;
  align-items: center;
  gap: 10px;
  padding: 7px 10px;
  border-radius: 10px;
  cursor: pointer;
}

.cmd-item.is-active {
  background: rgba(var(--v-theme-primary), 0.12);
}

.cmd-item-leading {
  width: 26px;
  height: 26px;
  flex-shrink: 0;
  display: flex;
  align-items: center;
  justify-content: center;
}

.tone-primary {
  color: rgb(var(--v-theme-primary));
}

.tone-image {
  color: #4caf50;
}

.tone-file {
  color: #ff9800;
}

.tone-bookmark {
  color: #ab47bc;
}

.tone-neutral {
  color: rgb(var(--v-theme-on-surface-variant));
}

.cmd-item-thumb {
  width: 26px;
  height: 26px;
  border-radius: 6px;
  object-fit: cover;
  display: block;
}

.cmd-item-content {
  flex: 1;
  min-width: 0;
}

.cmd-item-title {
  font-size: 14px;
  font-weight: 500;
  color: rgb(var(--v-theme-on-surface));
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.cmd-item-subtitle {
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.cmd-item-trailing {
  display: flex;
  align-items: center;
  gap: 4px;
  flex-shrink: 0;
}

.cmd-item-meta {
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
  white-space: nowrap;
}

.cmd-item-meta.meta-primary {
  color: rgb(var(--v-theme-primary));
  font-weight: 600;
}

.cmd-item-meta.meta-success {
  color: #4caf50;
}

.cmd-empty {
  display: flex;
  align-items: center;
  justify-content: center;
  padding: 28px 16px;
}

.cmd-sub-header {
  display: flex;
  align-items: center;
  padding: 10px 14px 10px 8px;
}

.cmd-sub-body {
  display: flex;
  flex-direction: column;
  gap: 12px;
  padding: 16px;
}

.cmd-sub-actions {
  display: flex;
  align-items: center;
  padding: 8px 14px;
}
</style>

<style>
.cmd-palette-dialog-content {
  align-self: flex-start !important;
  margin-top: min(10vh, 84px) !important;
}
</style>
