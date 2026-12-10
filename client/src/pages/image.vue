<template>
  <div ref="containerRef" class="images-page">
    <div class="row">
      <div class="page-head">
        <div class="page-icon">
          <v-icon icon="mdi-image-multiple-outline" size="22" />
        </div>
        <div>
          <div class="page-title">图床</div>
          <div class="page-subtitle">
            {{ activeSortLabel }}{{ search ? ` · 搜索“${search}”` : ' · 支持粘贴上传' }}
          </div>
        </div>
      </div>

      <div class="toolbar-actions desktop-toolbar">
        <div class="search-wrap">
          <v-text-field
            v-model="search"
            placeholder="搜索图片"
            prepend-inner-icon="mdi-magnify"
            density="comfortable"
            variant="filled"
            :loading="loading"
            hide-details
            single-line
            rounded="lg"
            color="primary"
            bg-color="surface-variant"
            class="search-field"
          />
        </div>

        <v-btn-toggle v-model="sortKey" mandatory divided class="sort-toggle">
          <v-btn
            v-for="option in sortOptions"
            :key="option.value"
            :value="option.value"
            :icon="option.icon"
            :title="option.label"
          />
        </v-btn-toggle>

        <v-btn v-if="canWrite" variant="tonal" prepend-icon="mdi-tag-multiple" @click="showTagManager = true">
          标签管理
        </v-btn>

        <v-btn v-if="canWrite" color="primary" prepend-icon="mdi-upload" @click="openUploadDialog">
          上传图片
        </v-btn>
      </div>
    </div>

    <div v-if="tags.length > 0" class="tag-filter-row">
      <v-chip
        :color="activeTagId === null ? 'primary' : undefined"
        :variant="activeTagId === null ? 'elevated' : 'outlined'"
        @click="activeTagId = null"
      >
        全部
      </v-chip>
      <v-chip
        v-for="tag in tags"
        :key="tag.id"
        :color="activeTagId === tag.id ? 'primary' : undefined"
        :variant="activeTagId === tag.id ? 'elevated' : 'outlined'"
        @click="activeTagId = tag.id"
      >
        {{ tag.name }}
      </v-chip>
    </div>

    <div v-if="isInitialLoading" class="images-grid">
      <v-skeleton-loader
        v-for="item in skeletonItems"
        :key="item"
        class="image-skeleton"
        type="image, article"
      />
    </div>

    <div v-else-if="list.length > 0" class="images-grid">
      <ImageCard
        v-for="image in list"
        :key="image.id"
        :image="image"
        :all-tags="tags"
        @renamed="handleImageRenamed"
        @remark-updated="handleImageRemarkUpdated"
        @deleted="handleImageDeleted"
        @tag-changed="handleImageTagChanged"
      />
    </div>

    <div v-else class="empty-state">
      <v-icon size="64" color="primary" class="mb-4">mdi-image-off-outline</v-icon>
      <h3 class="text-h6 mb-2">还没有图片</h3>
      <p class="empty-description">试试上传图片，或检查当前搜索条件</p>
    </div>

    <div v-if="loadingMore" class="pagination">
      <v-progress-circular indeterminate color="primary" size="32" />
    </div>
    <div v-else-if="!hasMore && list.length > 0" class="pagination pagination-text">
      没有更多图片了
    </div>
  </div>

  <div class="mobile-toolbar">
    <v-btn variant="text" prepend-icon="mdi-magnify" @click="showSearchDialog = true">
      搜索
    </v-btn>

    <v-menu>
      <template #activator="{ props }">
        <v-btn variant="text" prepend-icon="mdi-sort" v-bind="props">
          排序
        </v-btn>
      </template>
      <v-list>
        <v-list-item
          v-for="option in sortOptions"
          :key="option.value"
          :active="sortKey === option.value"
          @click="sortKey = option.value"
        >
          <template #prepend>
            <v-icon>{{ option.icon }}</v-icon>
          </template>
          <v-list-item-title>{{ option.label }}</v-list-item-title>
        </v-list-item>
      </v-list>
    </v-menu>

    <v-btn v-if="canWrite" variant="text" prepend-icon="mdi-tag-multiple" @click="showTagManager = true">
      标签
    </v-btn>

    <v-btn v-if="canWrite" color="primary" prepend-icon="mdi-upload" @click="openUploadDialog">
      上传
    </v-btn>
  </div>

  <v-dialog v-model="showSearchDialog" max-width="480">
    <v-card>
      <v-card-title class="dialog-title">搜索图片</v-card-title>
      <v-card-text>
        <v-text-field
          v-model="search"
          placeholder="按名称搜索"
          prepend-inner-icon="mdi-magnify"
          density="comfortable"
          variant="filled"
          hide-details
          autofocus
          rounded="lg"
          color="primary"
          bg-color="surface-variant"
        />
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn variant="text" @click="search = ''">清空</v-btn>
        <v-btn color="primary" @click="showSearchDialog = false">完成</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-dialog v-model="showUploadDialog" max-width="600" :persistent="uploading">
    <v-card>
      <v-card-title class="dialog-title">上传图片</v-card-title>
      <v-card-text>
        <div class="upload-tip">
          支持一次选择多张图片、拖入文件，或直接在页面中粘贴截图。
        </div>
        <v-file-input
          v-model="uploadFiles"
          label="选择或拖动图片到这里（支持多选）"
          accept="image/*"
          prepend-icon="mdi-paperclip"
          variant="outlined"
          rounded="lg"
          multiple
          chips
          show-size
          :disabled="uploading"
        />
        <v-text-field
          v-model="uploadRemark"
          label="备注（可选）"
          variant="outlined"
          density="comfortable"
          maxlength="2000"
          hide-details
          class="mb-3"
          :disabled="uploading"
        />
        <div v-if="tags.length > 0" class="upload-tags-section">
          <div class="text-caption text-medium-emphasis mb-1">标签</div>
          <div class="tag-chips-row">
            <v-chip
              v-for="tag in tags"
              :key="tag.id"
              :color="uploadSelectedTagIds.includes(tag.id) ? 'primary' : undefined"
              :variant="uploadSelectedTagIds.includes(tag.id) ? 'elevated' : 'outlined'"
              size="small"
              :disabled="uploading"
              @click="toggleUploadTag(tag.id)"
            >
              {{ tag.name }}
            </v-chip>
          </div>
        </div>
        <template v-if="uploading">
          <v-progress-linear
            :model-value="uploadPercent"
            color="primary"
            class="mt-4"
          />
          <div class="text-caption text-medium-emphasis text-end mt-1">
            {{ uploadStatusText }} ({{ uploadPercent }}%)
          </div>
        </template>
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn :disabled="uploading" @click="showUploadDialog = false">取消</v-btn>
        <v-btn color="primary" @click="uploadImage" :loading="uploading">上传</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-dialog v-model="showTagManager" max-width="480">
    <v-card>
      <v-card-title class="dialog-title">标签管理</v-card-title>
      <v-card-text class="tag-manager-body">
        <div class="tag-create-row">
          <v-text-field
            v-model="newTagName"
            label="新标签名称"
            variant="outlined"
            density="comfortable"
            hide-details
            @keydown.enter="createTag"
          />
          <v-btn color="primary" :loading="creatingTag" @click="createTag">添加</v-btn>
        </div>
        <v-list v-if="tags.length > 0" density="compact" class="tag-list">
          <v-list-item v-for="tag in tags" :key="tag.id">
            <v-list-item-title>{{ tag.name }}</v-list-item-title>
            <template #append>
              <v-btn
                icon="mdi-delete-outline"
                size="small"
                variant="text"
                color="error"
                @click="deleteTag(tag.id)"
              />
            </template>
          </v-list-item>
        </v-list>
        <div v-else class="text-medium-emphasis text-center pa-4">暂无标签</div>
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn @click="showTagManager = false">关闭</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-snackbar v-model="showAlert" :color="alertColor" timeout="3000" location="top">
    <v-icon start>{{ alertColor === 'success' ? 'mdi-check-circle' : 'mdi-alert-circle' }}</v-icon>
    {{ alertMessage }}
  </v-snackbar>
</template>

<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref, watch } from 'vue'
import { useRoute, useRouter } from 'vue-router'
import ImageCard from '../components/compose/ImageCard.vue'
import { server } from '../server'
import { useMainStore } from '../store/mainStore'
import { putWithUploadProgress } from '../utils/putWithUploadProgress'

const route = useRoute()
const router = useRouter()
const mainStore = useMainStore()
const canWrite = computed(() => mainStore.canWriteWorkspace)

type SortKey = 'time_desc' | 'time' | 'name'

interface TagItem {
  id: number
  name: string
}

const sortOptions: Array<{ value: SortKey; label: string; icon: string }> = [
  { value: 'time_desc', label: '最新上传', icon: 'mdi-clock-time-eight-outline' },
  { value: 'time', label: '最早上传', icon: 'mdi-clock-time-eight' },
  { value: 'name', label: '名称排序', icon: 'mdi-format-font-size-decrease' }
]

const showUploadDialog = ref(false)
const showSearchDialog = ref(false)
const showTagManager = ref(false)
const uploadFiles = ref<File[]>([])
const uploadRemark = ref('')
const uploadPercent = ref(0)
const uploadStatusText = ref('')
const page = ref(0)
const showAlert = ref(false)
const alertMessage = ref('')
const alertColor = ref('warning')
const sortKey = ref<SortKey>('time_desc')
const search = ref('')
const loading = ref(false)
const loadingMore = ref(false)
const uploading = ref(false)
const hasMore = ref(true)
const containerRef = ref<HTMLElement | null>(null)
const list = ref<any[]>([])
const tags = ref<TagItem[]>([])
const activeTagId = ref<number | null>(null)
const newTagName = ref('')
const creatingTag = ref(false)
const uploadSelectedTagIds = ref<number[]>([])

const PAGE_SIZE = 30
const skeletonItems = Array.from({ length: 8 }, (_, index) => index)

const isInitialLoading = computed(() => loading.value && list.value.length === 0)
const activeSortLabel = computed(() => {
  return sortOptions.find((option) => option.value === sortKey.value)?.label || '最新上传'
})

const showAlert3s = (message: string, color = 'warning') => {
  alertColor.value = color
  showAlert.value = true
  alertMessage.value = message
}

const openUploadDialog = () => {
  uploadSelectedTagIds.value = []
  uploadRemark.value = ''
  uploadPercent.value = 0
  uploadStatusText.value = ''
  showUploadDialog.value = true
}

const toggleUploadTag = (id: number) => {
  const idx = uploadSelectedTagIds.value.indexOf(id)
  if (idx >= 0) {
    uploadSelectedTagIds.value.splice(idx, 1)
  } else {
    uploadSelectedTagIds.value.push(id)
  }
}

const uploadImage = async () => {
  const selected = Array.isArray(uploadFiles.value)
    ? uploadFiles.value
    : uploadFiles.value
      ? [uploadFiles.value]
      : []

  if (selected.length === 0) {
    showAlert3s('请选择至少一张图片')
    return
  }

  try {
    uploading.value = true
    const totalCount = selected.length
    const remark = uploadRemark.value.trim()

    for (let i = 0; i < totalCount; i++) {
      const current = selected[i]
      const mimeType = current.type || 'image/png'
      uploadStatusText.value = `正在上传 ${i + 1}/${totalCount}: ${current.name}`

      const uploadUrl = await server.image_bed.getUploadUrl.query({
        filename: current.name,
        type: mimeType
      })

      await putWithUploadProgress(uploadUrl.url, current, mimeType, (loaded, total) => {
        const fileRatio = total > 0 ? Math.min(1, loaded / total) : 0
        uploadPercent.value = Math.min(100, Math.round(((i + fileRatio) / totalCount) * 100))
      })

      const result = await server.image_bed.addImage.mutate({
        name: current.name,
        filename: uploadUrl.filename,
        remark
      })

      if (uploadSelectedTagIds.value.length > 0 && result.insertId) {
        await Promise.all(
          uploadSelectedTagIds.value.map((tagId) =>
            server.image_bed.addTagToImage.mutate({ image_id: result.insertId, tag_id: tagId })
          )
        )
      }

      uploadPercent.value = Math.round(((i + 1) / totalCount) * 100)
    }

    uploadFiles.value = []
    uploadRemark.value = ''
    uploadSelectedTagIds.value = []
    showUploadDialog.value = false
    showAlert3s(totalCount > 1 ? `已成功上传 ${totalCount} 张图片` : '图片上传成功', 'success')
    await getList()
  } catch (error: any) {
    console.error('上传图片失败:', error)
    showAlert3s(error?.message || '上传失败，请稍后重试', 'error')
  } finally {
    uploading.value = false
    uploadPercent.value = 0
    uploadStatusText.value = ''
  }
}

function handleImageRenamed(id: number, name: string) {
  const target = list.value.find((item) => item.id === id)
  if (target) target.name = name
}

function handleImageRemarkUpdated(id: number, remark: string) {
  const target = list.value.find((item) => item.id === id)
  if (target) target.remark = remark
}

function handleImageDeleted(id: number) {
  list.value = list.value.filter((item) => item.id !== id)
  showAlert3s('图片已删除', 'success')
}

function handleImageTagChanged() {
  if (activeTagId.value !== null) {
    void getList()
  }
}

function pasteHandler(e: ClipboardEvent) {
  if (!canWrite.value) return
  const target = e.target as HTMLElement | null
  if (
    !showUploadDialog.value &&
    target &&
    (target.tagName === 'INPUT' || target.tagName === 'TEXTAREA' || target.isContentEditable)
  ) {
    return
  }

  const items = e.clipboardData?.items
  if (!items?.length) return

  const pastedImages = Array.from(items)
    .filter((item) => item.kind === 'file' && item.type.startsWith('image/'))
    .map((item) => item.getAsFile())
    .filter((f): f is File => Boolean(f))

  if (pastedImages.length === 0) return

  e.preventDefault()
  uploadFiles.value = showUploadDialog.value
    ? [...uploadFiles.value, ...pastedImages]
    : pastedImages
  showUploadDialog.value = true
}

async function loadTags() {
  tags.value = await server.image_bed.listTags.query() as TagItem[]
}

async function createTag() {
  const name = newTagName.value.trim()
  if (!name) return

  creatingTag.value = true
  try {
    await server.image_bed.createTag.mutate({ name })
    newTagName.value = ''
    await loadTags()
  } catch (error) {
    console.error('创建标签失败:', error)
    showAlert3s('创建标签失败')
  } finally {
    creatingTag.value = false
  }
}

async function deleteTag(id: number) {
  try {
    await server.image_bed.deleteTag.mutate({ id })
    if (activeTagId.value === id) {
      activeTagId.value = null
    }
    await loadTags()
    await getList()
  } catch (error) {
    console.error('删除标签失败:', error)
    showAlert3s('删除标签失败')
  }
}

async function getList() {
  if (loading.value) return

  loading.value = true
  try {
    const result = await server.image_bed.list.query({
      user_id: 'admin',
      offset: 0,
      sort: sortKey.value,
      search: search.value,
      tag_id: activeTagId.value
    })
    list.value = result
    page.value = 1
    hasMore.value = result.length >= PAGE_SIZE
  } catch (error) {
    console.error('获取图片列表失败:', error)
    showAlert3s('获取图片失败，请稍后重试')
  } finally {
    loading.value = false
  }
}

async function loadMore() {
  if (loading.value || loadingMore.value || !hasMore.value) return

  loadingMore.value = true
  try {
    const more = await server.image_bed.list.query({
      user_id: 'admin',
      offset: page.value,
      sort: sortKey.value,
      search: search.value,
      tag_id: activeTagId.value
    })
    if (more.length === 0) {
      hasMore.value = false
      return
    }
    list.value.push(...more)
    page.value++
    if (more.length < PAGE_SIZE) {
      hasMore.value = false
    }
  } catch (error) {
    console.error('加载更多图片失败:', error)
    showAlert3s('加载更多失败，请稍后重试')
  } finally {
    loadingMore.value = false
  }
}

let skipActiveTagWatch = false
let lastWorkspaceId = mainStore.activeGroupId

watch(sortKey, () => {
  getList()
})

watch(activeTagId, () => {
  if (skipActiveTagWatch) {
    skipActiveTagWatch = false
    return
  }
  getList()
})

let searchTimer: number | null = null
watch(search, () => {
  if (searchTimer) {
    clearTimeout(searchTimer)
  }
  searchTimer = window.setTimeout(async () => {
    await getList()
  }, 400)
})

let scrollTimer: number | null = null
const handleScroll = () => {
  if (scrollTimer) {
    clearTimeout(scrollTimer)
  }

  scrollTimer = window.setTimeout(() => {
    if (loading.value || loadingMore.value || !hasMore.value) return

    const container = containerRef.value?.parentElement || window
    const scrollTop = container === window
      ? window.scrollY || document.documentElement.scrollTop
      : (container as HTMLElement).scrollTop
    const scrollHeight = container === window
      ? document.documentElement.scrollHeight
      : (container as HTMLElement).scrollHeight
    const clientHeight = container === window
      ? window.innerHeight
      : (container as HTMLElement).clientHeight

    if (scrollTop + clientHeight >= scrollHeight - 100) {
      loadMore()
    }
  }, 200)
}

watch(() => mainStore.refreshTrigger, () => {
  const workspaceChanged = mainStore.activeGroupId !== lastWorkspaceId
  lastWorkspaceId = mainStore.activeGroupId
  if (workspaceChanged && activeTagId.value !== null) {
    skipActiveTagWatch = true
    activeTagId.value = null
  }
  void loadTags()
  void getList()
})

function consumeUploadQuery() {
  if (route.query.action === 'upload' && canWrite.value) {
    openUploadDialog()
    const nextQuery = { ...route.query }
    delete nextQuery.action
    void router.replace({ query: nextQuery })
  }
}

watch(() => route.query.action, () => {
  consumeUploadQuery()
})

onMounted(() => {
  document.addEventListener('paste', pasteHandler)
  window.addEventListener('scroll', handleScroll, { passive: true })
  loadTags()
  getList()
  consumeUploadQuery()
})

onUnmounted(() => {
  document.removeEventListener('paste', pasteHandler)
  window.removeEventListener('scroll', handleScroll)
  if (searchTimer) {
    clearTimeout(searchTimer)
  }
  if (scrollTimer) {
    clearTimeout(scrollTimer)
  }
})
</script>

<style scoped>
.images-page {
  min-height: 100%;
  padding-bottom: 32px;
}

.row {
  display: flex;
  justify-content: space-between;
  align-items: center;
  gap: 16px;
}

.page-head {
  display: flex;
  align-items: center;
  gap: 14px;
  min-width: 0;
}

.page-icon {
  display: flex;
  align-items: center;
  justify-content: center;
  width: 44px;
  height: 44px;
  border-radius: 14px;
  background: rgb(var(--v-theme-surface-variant));
  color: rgb(var(--v-theme-primary));
  flex-shrink: 0;
}

.page-title {
  font-size: 28px;
  font-weight: 700;
  line-height: 1.2;
}

.page-subtitle {
  margin-top: 4px;
  color: rgb(var(--v-theme-on-surface-variant));
  font-size: 14px;
}

.toolbar-actions {
  display: flex;
  align-items: center;
  gap: 16px;
  flex: 1;
  min-width: 0;
  justify-content: flex-end;
}

.search-wrap {
  flex: 1 1 320px;
  min-width: 220px;
  max-width: 520px;
}

.search-field {
  width: 100%;
}

.sort-toggle {
  flex-shrink: 0;
  scrollbar-width: none;
  -ms-overflow-style: none;
}

.tag-filter-row {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  padding: 12px 0 4px;
}

.tag-manager-body {
  display: flex;
  flex-direction: column;
  gap: 16px;
}

.tag-create-row {
  display: flex;
  gap: 12px;
  align-items: center;
}

.tag-list {
  border: 1px solid rgba(var(--v-theme-on-surface), 0.08);
  border-radius: 12px;
  padding: 0;
}

.images-grid {
  display: grid;
  grid-template-columns: repeat(auto-fill, minmax(280px, 1fr));
  gap: 16px;
  padding: 20px 0 16px;
}

.image-skeleton {
  border-radius: 20px;
}

.empty-state {
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  text-align: center;
  min-height: 320px;
  margin: 24px 0;
  padding: 32px 24px;
  border-radius: 20px;
  background: rgb(var(--v-theme-surface));
}

.empty-description {
  color: rgb(var(--v-theme-on-surface-variant));
}

.pagination {
  display: flex;
  justify-content: center;
  padding: 8px 0 24px;
}

.pagination-text {
  color: rgb(var(--v-theme-on-surface-variant));
}

.dialog-title {
  padding-bottom: 0;
  font-size: 18px;
  font-weight: 700;
}

.upload-tip {
  margin-bottom: 16px;
  color: rgb(var(--v-theme-on-surface-variant));
  line-height: 1.6;
}

.upload-tags-section {
  margin-top: 8px;
}

.tag-chips-row {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
}

.mobile-toolbar {
  display: none;
}

@media (max-width: 900px) {
  .desktop-toolbar {
    display: none;
  }

  .images-page {
    padding-bottom: calc(env(safe-area-inset-bottom, 0px) + 104px);
  }

  .mobile-toolbar {
    position: fixed;
    left: 0;
    right: 0;
    bottom: 0;
    z-index: 30;
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 10px;
    padding: 10px 12px calc(env(safe-area-inset-bottom, 0px) + 10px);
    border: 1px solid rgba(var(--v-theme-on-surface), 0.08);
    background: rgba(var(--v-theme-surface), 0.96);
    backdrop-filter: blur(12px);
    box-shadow: 0 12px 28px rgba(15, 23, 42, 0.16);
  }

  .mobile-toolbar > * {
    flex: 1 1 auto;
    min-width: 0;
  }
}

@media (max-width: 760px) {
  .row {
    align-items: flex-start;
  }

  .page-title {
    font-size: 24px;
  }

  .page-subtitle {
    display: none;
  }
}
</style>