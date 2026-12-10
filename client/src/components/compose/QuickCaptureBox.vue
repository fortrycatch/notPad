<template>
  <div
    class="capture-card"
    :class="{ 'is-dragging': isDraggingOver }"
    @dragenter.prevent="handleDragEnter"
    @dragover.prevent="handleDragOver"
    @dragleave.prevent="handleDragLeave"
    @drop.prevent="handleDrop"
  >
    <div v-if="isDraggingOver" class="capture-drop-overlay">
      <v-icon size="28" color="primary">mdi-cloud-upload-outline</v-icon>
      <span class="text-body-2 mt-1">松开上传图片</span>
    </div>

    <textarea
      ref="textareaRef"
      v-model="text"
      rows="2"
      class="capture-textarea"
      placeholder="记点什么…"
      :disabled="submitting"
      @input="autoGrow"
      @keydown="handleKeydown"
      @paste="handlePaste"
    />

    <!-- Detected URL Bar -->
    <div v-if="detectedUrl" class="capture-url-bar">
      <v-icon size="15" color="primary" class="flex-shrink-0">mdi-link-variant</v-icon>
      <span class="capture-url-text">{{ detectedUrl }}</span>
      <v-btn
        size="x-small"
        color="primary"
        variant="tonal"
        :loading="savingBookmark"
        :disabled="submitting"
        @click="saveDetectedUrlAsBookmark"
      >
        存书签
      </v-btn>
    </div>

    <!-- Attached Images -->
    <div v-if="attachments.length > 0" class="capture-attachments">
      <div
        v-for="att in attachments"
        :key="att.uid"
        class="capture-thumb"
        :class="{ 'is-error': att.status === 'error' }"
      >
        <img :src="att.previewUrl" :alt="att.name" class="capture-thumb-img" />
        <div v-if="att.status === 'uploading'" class="capture-thumb-mask">
          <v-progress-circular
            :model-value="att.percent"
            :indeterminate="att.percent === 0"
            size="22"
            width="2"
            color="white"
          />
        </div>
        <div
          v-else-if="att.status === 'error'"
          class="capture-thumb-mask capture-thumb-mask--err"
          title="点击重试"
          @click="retryUpload(att)"
        >
          <v-icon size="18" color="white">mdi-refresh</v-icon>
        </div>
        <button
          type="button"
          class="capture-thumb-remove"
          title="移除"
          @click="removeAttachment(att.uid)"
        >
          <v-icon size="12" color="white">mdi-close</v-icon>
        </button>
      </div>
    </div>

    <!-- Selected Tags -->
    <div v-if="selectedTagItems.length > 0" class="capture-selected-tags">
      <v-chip
        v-for="tag in selectedTagItems"
        :key="tag.id"
        size="x-small"
        color="primary"
        variant="tonal"
        closable
        @click:close="toggleTag(tag.id)"
      >
        {{ tag.name }}
      </v-chip>
    </div>

    <!-- Footer -->
    <div class="capture-footer">
      <div class="capture-tools">
        <input
          ref="fileInputRef"
          type="file"
          accept="image/*"
          multiple
          class="d-none"
          @change="handleFileInput"
        />
        <v-btn
          icon="mdi-image-plus-outline"
          variant="text"
          size="small"
          density="comfortable"
          title="上传图片"
          :disabled="submitting"
          @click="fileInputRef?.click()"
        />

        <v-menu v-model="tagMenuOpen" :close-on-content-click="false" location="bottom start">
          <template #activator="{ props: menuProps }">
            <v-btn
              v-bind="menuProps"
              icon="mdi-tag-outline"
              variant="text"
              size="small"
              density="comfortable"
              :color="selectedTagIds.length > 0 ? 'primary' : undefined"
              title="标签"
              :disabled="submitting"
              @click="ensureTagsLoaded"
            />
          </template>
          <v-list density="compact" min-width="170" max-height="240">
            <v-list-item v-if="tagsLoading" disabled>
              <v-list-item-title class="text-caption text-medium-emphasis">加载中…</v-list-item-title>
            </v-list-item>
            <template v-else-if="allTags.length > 0">
              <v-list-item v-for="tag in allTags" :key="tag.id" @click="toggleTag(tag.id)">
                <template #prepend>
                  <v-icon size="18" :color="selectedTagIds.includes(tag.id) ? 'primary' : undefined">
                    {{ selectedTagIds.includes(tag.id) ? 'mdi-checkbox-marked' : 'mdi-checkbox-blank-outline' }}
                  </v-icon>
                </template>
                <v-list-item-title class="text-body-2">{{ tag.name }}</v-list-item-title>
              </v-list-item>
            </template>
            <v-list-item v-else disabled>
              <v-list-item-title class="text-caption text-medium-emphasis">暂无标签</v-list-item-title>
            </v-list-item>
          </v-list>
        </v-menu>
      </div>

      <div class="capture-actions">
        <v-btn
          v-if="isPureUrl && attachments.length === 0"
          variant="text"
          size="small"
          :disabled="submitting"
          @click="publishAsNote"
        >
          发闪念
        </v-btn>
        <v-btn
          v-if="isPureUrl && attachments.length === 0"
          color="primary"
          size="small"
          :loading="savingBookmark"
          :disabled="submitting"
          @click="saveDetectedUrlAsBookmark"
        >
          存书签
        </v-btn>
        <v-btn
          v-else
          color="primary"
          size="small"
          :loading="submitting || hasUploading"
          :disabled="!canSubmit"
          @click="handlePrimarySubmit"
        >
          {{ !text.trim() && doneAttachments.length > 0 ? '完成' : '发布' }}
        </v-btn>
      </div>
    </div>

    <v-snackbar v-model="snack.show" :color="snack.color" :timeout="2400" location="top">
      {{ snack.text }}
    </v-snackbar>
  </div>
</template>

<script setup lang="ts">
import { computed, nextTick, onBeforeUnmount, reactive, ref, watch } from 'vue'
import { server } from '../../server'
import { useMainStore } from '../../store/mainStore'
import { putWithUploadProgress } from '../../utils/putWithUploadProgress'
import { resolveAssetUrl } from '../../utils/assetUrl'

interface TagItem {
  id: number
  name: string
}

interface ImageAttachment {
  uid: string
  file: File
  name: string
  previewUrl: string
  status: 'uploading' | 'done' | 'error'
  percent: number
  publicUrl: string
  imageId: number | null
}

const emit = defineEmits<{
  (e: 'captured', payload: { kind: 'murmur' | 'note' | 'image' | 'bookmark' }): void
}>()

const mainStore = useMainStore()

const text = ref('')
const isDraggingOver = ref(false)
let dragDepth = 0

const textareaRef = ref<HTMLTextAreaElement | null>(null)
const fileInputRef = ref<HTMLInputElement | null>(null)

const attachments = ref<ImageAttachment[]>([])
const submitting = ref(false)
const savingBookmark = ref(false)

const tagMenuOpen = ref(false)
const tagsLoading = ref(false)
const allTags = ref<TagItem[]>([])
const selectedTagIds = ref<number[]>([])
let tagsScopeKey: string | null = null

const snack = reactive({ show: false, text: '', color: 'success' })
function toast(message: string, color = 'success') {
  snack.text = message
  snack.color = color
  snack.show = true
}

const URL_EXTRACT_RE = /https?:\/\/[^\s<>"'`]+/i

function isStrictHttpUrl(raw: string): boolean {
  try {
    const u = new URL(raw)
    return u.protocol === 'http:' || u.protocol === 'https:'
  } catch {
    return false
  }
}

const detectedUrl = computed(() => {
  const match = text.value.match(URL_EXTRACT_RE)
  if (!match) return ''
  const candidate = match[0].replace(/[.,;:!?)\]}]+$/, '')
  return isStrictHttpUrl(candidate) ? candidate : ''
})

const isPureUrl = computed(() => {
  const trimmed = text.value.trim()
  if (!trimmed || !detectedUrl.value) return false
  return trimmed === detectedUrl.value
})

const hasUploading = computed(() => attachments.value.some((a) => a.status === 'uploading'))
const doneAttachments = computed(() => attachments.value.filter((a) => a.status === 'done'))

const canSubmit = computed(() => {
  if (submitting.value || savingBookmark.value || hasUploading.value) return false
  return text.value.trim().length > 0 || doneAttachments.value.length > 0
})

const selectedTagItems = computed(() =>
  allTags.value.filter((t) => selectedTagIds.value.includes(t.id))
)

function autoGrow() {
  const el = textareaRef.value
  if (!el) return
  el.style.height = 'auto'
  el.style.height = `${Math.min(Math.max(el.scrollHeight, 48), 220)}px`
}

async function ensureTagsLoaded() {
  const scope = mainStore.activeGroupId ?? '__personal'
  if (tagsScopeKey === scope) return
  tagsLoading.value = true
  try {
    allTags.value = (await server.notepad.listTags.query()) as TagItem[]
    tagsScopeKey = scope
  } catch {
    allTags.value = []
  } finally {
    tagsLoading.value = false
  }
}

function toggleTag(id: number) {
  const idx = selectedTagIds.value.indexOf(id)
  if (idx >= 0) selectedTagIds.value.splice(idx, 1)
  else selectedTagIds.value.push(id)
}

function fallbackTitleFromUrl(raw: string): string {
  try {
    const u = new URL(raw)
    const path = u.pathname && u.pathname !== '/' ? u.pathname.slice(0, 60) : ''
    return `${u.hostname}${path}`
  } catch {
    return raw.slice(0, 120)
  }
}

async function uploadAttachment(att: ImageAttachment) {
  att.status = 'uploading'
  att.percent = 0
  try {
    const mimeType = att.file.type || 'image/png'
    const filename = att.name || `capture-${Date.now()}.png`
    const uploadUrl = await server.image_bed.getUploadUrl.query({
      filename,
      type: mimeType,
    })
    await putWithUploadProgress(uploadUrl.url, att.file, mimeType, (loaded, total) => {
      if (total > 0) {
        att.percent = Math.min(99, Math.round((loaded / total) * 100))
      }
    })
    const added = await server.image_bed.addImage.mutate({
      name: filename,
      filename: uploadUrl.filename,
      remark: '',
    })
    att.imageId = added?.insertId ? Number(added.insertId) : null
    att.publicUrl = resolveAssetUrl(uploadUrl.filename, uploadUrl.public_url)
    att.percent = 100
    att.status = 'done'
  } catch (err: any) {
    console.error('上传图片失败:', err)
    att.status = 'error'
    toast(err?.message || '上传失败', 'error')
  }
}

function enqueueImageFiles(files: File[]) {
  const imageFiles = files.filter((f) => f.type.startsWith('image/'))
  if (imageFiles.length === 0) return

  for (const file of imageFiles) {
    const ext = file.type.split('/')[1]?.replace(/[^a-z0-9]/gi, '') || 'png'
    const name = file.name && file.name !== 'image.png'
      ? file.name
      : `paste-${Date.now()}-${Math.random().toString(36).slice(2, 6)}.${ext}`

    const att = reactive<ImageAttachment>({
      uid: `${Date.now()}-${Math.random().toString(36).slice(2, 8)}`,
      file,
      name,
      previewUrl: URL.createObjectURL(file),
      status: 'uploading',
      percent: 0,
      publicUrl: '',
      imageId: null,
    })
    attachments.value.push(att)
    void uploadAttachment(att)
  }
}

function retryUpload(att: ImageAttachment) {
  if (att.status === 'uploading') return
  void uploadAttachment(att)
}

function removeAttachment(uid: string) {
  const idx = attachments.value.findIndex((a) => a.uid === uid)
  if (idx < 0) return
  const removed = attachments.value[idx]
  URL.revokeObjectURL(removed.previewUrl)
  attachments.value.splice(idx, 1)
  if (removed.imageId) {
    server.image_bed.delete.mutate({ id: removed.imageId }).catch(() => {})
  }
}

function clearAttachments() {
  for (const att of attachments.value) {
    URL.revokeObjectURL(att.previewUrl)
  }
  attachments.value = []
}

function handlePaste(e: ClipboardEvent) {
  const items = e.clipboardData?.items
  if (!items?.length) return

  const pastedImages = Array.from(items)
    .filter((item) => item.kind === 'file' && item.type.startsWith('image/'))
    .map((item) => item.getAsFile())
    .filter((f): f is File => Boolean(f))

  if (pastedImages.length > 0) {
    e.preventDefault()
    enqueueImageFiles(pastedImages)
  }
}

function handleFileInput(e: Event) {
  const input = e.target as HTMLInputElement
  if (input.files?.length) {
    enqueueImageFiles(Array.from(input.files))
  }
  input.value = ''
}

function handleDragEnter(e: DragEvent) {
  if (!e.dataTransfer?.types?.includes('Files')) return
  dragDepth++
  isDraggingOver.value = true
}

function handleDragOver(e: DragEvent) {
  if (e.dataTransfer) {
    e.dataTransfer.dropEffect = 'copy'
  }
}

function handleDragLeave() {
  dragDepth = Math.max(0, dragDepth - 1)
  if (dragDepth === 0) {
    isDraggingOver.value = false
  }
}

function handleDrop(e: DragEvent) {
  dragDepth = 0
  isDraggingOver.value = false
  const files = e.dataTransfer?.files
  if (!files?.length) return
  const imgs = Array.from(files).filter((f) => f.type.startsWith('image/'))
  if (imgs.length > 0) {
    enqueueImageFiles(imgs)
  }
}

function handleKeydown(e: KeyboardEvent) {
  if (e.isComposing || e.keyCode === 229) return

  if (e.key === 'Enter' && (!e.shiftKey || e.ctrlKey || e.metaKey)) {
    e.preventDefault()
    if (isPureUrl.value && attachments.value.length === 0) {
      void saveDetectedUrlAsBookmark()
    } else {
      void handlePrimarySubmit()
    }
  }
}

async function saveDetectedUrlAsBookmark() {
  const url = detectedUrl.value
  if (!url || savingBookmark.value || submitting.value) return

  savingBookmark.value = true
  const extraNote = text.value.replace(url, '').trim()
  let title = fallbackTitleFromUrl(url)
  let description = extraNote
  let content: string | undefined

  try {
    const res = await server.bookmark.fetchUrl.query({ url })
    if (res.title) title = res.title
    if (res.description) {
      description = extraNote ? `${extraNote}\n${res.description}` : res.description
    }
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
    text.value = ''
    selectedTagIds.value = []
    await nextTick()
    autoGrow()
    emit('captured', { kind: 'bookmark' })
    toast('已存书签')
  } catch (err: any) {
    toast(err?.message || '保存失败', 'error')
  } finally {
    savingBookmark.value = false
  }
}

async function publishAsNote() {
  const raw = text.value.trim()
  const uploaded = doneAttachments.value
  if (!raw && uploaded.length === 0) return

  if (!raw && uploaded.length > 0) {
    clearAttachments()
    emit('captured', { kind: 'image' })
    toast('已上传')
    return
  }

  submitting.value = true
  try {
    const lines = raw.split(/\r?\n/)
    let title = ''
    let body = ''

    if (lines.length === 1 && raw.length <= 200) {
      title = raw
      body = ''
    } else if (lines.length > 1) {
      title = lines[0].trim().slice(0, 200) || raw.slice(0, 120)
      body = lines.slice(1).join('\n').trim()
    } else {
      title = `${raw.slice(0, 120)}…`
      body = raw
    }

    if (uploaded.length > 0) {
      const mdImages = uploaded.map((img) => `![${img.name}](${img.publicUrl})`).join('\n\n')
      body = body ? `${body}\n\n${mdImages}` : mdImages
    }

    const created = (await server.notepad.createNote.mutate({
      title,
      content: body,
    })) as { id: string } | null

    if (created?.id && selectedTagIds.value.length > 0) {
      await Promise.all(
        selectedTagIds.value.map((tagId) =>
          server.notepad.addTagToNote.mutate({ note_id: created.id, tag_id: tagId })
        )
      )
    }

    const isMurmurPost = body === ''
    text.value = ''
    selectedTagIds.value = []
    clearAttachments()
    await nextTick()
    autoGrow()
    emit('captured', { kind: isMurmurPost ? 'murmur' : 'note' })
    toast('已发布')
  } catch (err: any) {
    toast(err?.message || '发布失败', 'error')
  } finally {
    submitting.value = false
  }
}

async function handlePrimarySubmit() {
  if (!canSubmit.value) return
  await publishAsNote()
}

watch(
  () => mainStore.activeGroupId,
  () => {
    tagsScopeKey = null
    allTags.value = []
    selectedTagIds.value = []
    clearAttachments()
  }
)

onBeforeUnmount(() => {
  clearAttachments()
})
</script>

<style scoped>
.capture-card {
  position: relative;
  border-radius: 16px;
  background: rgb(var(--v-theme-surface));
  padding: 12px 14px 8px;
}

.capture-card.is-dragging {
  outline: 2px dashed rgb(var(--v-theme-primary));
  outline-offset: -2px;
}

.capture-drop-overlay {
  position: absolute;
  inset: 0;
  z-index: 4;
  border-radius: 16px;
  background: rgba(var(--v-theme-surface), 0.92);
  display: flex;
  flex-direction: column;
  align-items: center;
  justify-content: center;
  color: rgb(var(--v-theme-primary));
  pointer-events: none;
}

.capture-textarea {
  width: 100%;
  min-height: 48px;
  max-height: 220px;
  resize: none;
  border: none;
  outline: none;
  background: transparent;
  font-family: inherit;
  font-size: 15px;
  line-height: 1.55;
  color: rgb(var(--v-theme-on-surface));
}

.capture-textarea::placeholder {
  color: rgba(var(--v-theme-on-surface), 0.42);
}

.capture-url-bar {
  display: flex;
  align-items: center;
  gap: 8px;
  margin-top: 6px;
  padding: 6px 10px;
  border-radius: 10px;
  background: rgba(var(--v-theme-primary), 0.08);
}

.capture-url-text {
  flex: 1;
  min-width: 0;
  font-size: 12px;
  color: rgb(var(--v-theme-on-surface-variant));
  white-space: nowrap;
  overflow: hidden;
  text-overflow: ellipsis;
}

.capture-attachments {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-top: 8px;
}

.capture-thumb {
  position: relative;
  width: 64px;
  height: 64px;
  border-radius: 10px;
  overflow: hidden;
  background: rgba(var(--v-theme-on-surface), 0.05);
}

.capture-thumb-img {
  width: 100%;
  height: 100%;
  object-fit: cover;
  display: block;
}

.capture-thumb-mask {
  position: absolute;
  inset: 0;
  background: rgba(0, 0, 0, 0.5);
  display: flex;
  align-items: center;
  justify-content: center;
}

.capture-thumb-mask--err {
  background: rgba(211, 47, 47, 0.72);
  cursor: pointer;
}

.capture-thumb-remove {
  position: absolute;
  top: 3px;
  right: 3px;
  width: 18px;
  height: 18px;
  border-radius: 999px;
  border: none;
  background: rgba(0, 0, 0, 0.6);
  display: flex;
  align-items: center;
  justify-content: center;
  cursor: pointer;
}

.capture-selected-tags {
  display: flex;
  flex-wrap: wrap;
  gap: 6px;
  margin-top: 8px;
}

.capture-footer {
  display: flex;
  align-items: center;
  justify-content: space-between;
  gap: 8px;
  margin-top: 6px;
  padding-top: 6px;
  border-top: 1px solid rgba(var(--v-theme-on-surface), 0.06);
}

.capture-tools {
  display: flex;
  align-items: center;
  gap: 2px;
}

.capture-actions {
  display: flex;
  align-items: center;
  gap: 6px;
}
</style>
