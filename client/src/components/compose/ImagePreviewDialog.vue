<template>
  <v-dialog
    :model-value="modelValue"
    max-width="min(1100px, 96vw)"
    @update:model-value="emit('update:modelValue', $event)"
  >
    <v-card class="preview-dialog">
      <v-card-title class="preview-header">
        <div class="preview-header__meta">
          <div class="preview-title">{{ currentName }}</div>
          <div v-if="imageSize || imageDate" class="preview-subtitle">
            {{ imageSize ? formatFileSize(imageSize) : '' }}{{ imageSize && imageDate ? ' · ' : '' }}{{ imageDate ? formatDate(imageDate, true) : '' }}
          </div>
        </div>
        <v-btn icon="mdi-close" variant="text" @click="close" />
      </v-card-title>

      <v-card-text class="preview-content">
        <v-img
          :src="imageUrl"
          :alt="currentName"
          max-height="72vh"
          contain
          class="preview-image"
          @click="openViewer"
        />

        <div v-if="currentRemark" class="preview-remark">
          <v-icon size="16" class="mr-1 text-medium-emphasis">mdi-text-box-outline</v-icon>
          <span>{{ currentRemark }}</span>
        </div>

        <div v-if="imageTags.length > 0" class="preview-tags">
          <v-chip
            v-for="tag in imageTags"
            :key="tag.id"
            size="small"
            :closable="canWrite"
            @click:close="removeTag(tag.id)"
          >
            {{ tag.name }}
          </v-chip>
        </div>
      </v-card-text>

      <v-card-actions class="preview-actions">
        <v-btn prepend-icon="mdi-download" @click="download">
          下载
        </v-btn>
        <v-btn prepend-icon="mdi-link-variant" @click="copyUrl">
          图片链接
        </v-btn>
        <v-btn prepend-icon="mdi-language-markdown" @click="copyMarkdown">
          Markdown
        </v-btn>
        <template v-if="imageId">
          <v-btn v-if="canWrite" prepend-icon="mdi-pencil" @click="startRename">
            重命名
          </v-btn>
          <v-btn v-if="canWrite" prepend-icon="mdi-note-edit-outline" @click="startRemark">
            备注
          </v-btn>
          <v-menu v-if="canWrite" :close-on-content-click="false">
            <template #activator="{ props: menuProps }">
              <v-btn v-bind="menuProps" prepend-icon="mdi-tag-plus">
                标签
              </v-btn>
            </template>
            <v-list density="compact" min-width="200">
            <v-list-item
              v-for="tag in effectiveAllTags"
              :key="tag.id"
              @click="toggleTag(tag)"
            >
              <template #prepend>
                <v-icon :color="isTagged(tag.id) ? 'primary' : undefined">
                  {{ isTagged(tag.id) ? 'mdi-checkbox-marked' : 'mdi-checkbox-blank-outline' }}
                </v-icon>
              </template>
              <v-list-item-title>{{ tag.name }}</v-list-item-title>
            </v-list-item>
            <v-list-item v-if="effectiveAllTags.length === 0" disabled>
                <v-list-item-title class="text-medium-emphasis">暂无标签</v-list-item-title>
              </v-list-item>
            </v-list>
          </v-menu>
          <v-btn prepend-icon="mdi-tune" @click="showOssConfig = true">
            图片处理
          </v-btn>
          <v-btn
            v-if="canWrite"
            :prepend-icon="isBookmarked ? 'mdi-bookmark' : 'mdi-bookmark-plus-outline'"
            :color="isBookmarked ? 'primary' : undefined"
            @click="showBookmarkDialog = true"
          >
            收藏
          </v-btn>
          <v-btn
            v-if="canWrite"
            color="error"
            variant="text"
            prepend-icon="mdi-delete-outline"
            @click="showDeleteDialog = true"
          >
            删除
          </v-btn>
        </template>
        <v-spacer />
        <v-btn variant="text" @click="close">关闭</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <AddBookmarkDialog
    v-if="imageId && canWrite"
    v-model="showBookmarkDialog"
    resource-type="image"
    :resource-id="String(imageId)"
    :resource-title="currentName"
    :resource-url="imageUrl"
    @bookmarked="isBookmarked = true"
  />

  <v-dialog v-if="imageId && canWrite" v-model="showRenameDialog" max-width="420">
    <v-card>
      <v-card-title>重命名图片</v-card-title>
      <v-card-text>
        <v-text-field
          v-model="renameValue"
          label="新名称"
          variant="outlined"
          hide-details
          autofocus
          @keydown.enter="confirmRename"
        />
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn @click="showRenameDialog = false">取消</v-btn>
        <v-btn color="primary" :loading="renaming" @click="confirmRename">确定</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-dialog v-if="imageId && canWrite" v-model="showRemarkDialog" max-width="460">
    <v-card>
      <v-card-title>编辑备注</v-card-title>
      <v-card-text>
        <v-textarea
          v-model="remarkValue"
          label="备注"
          variant="outlined"
          rows="3"
          maxlength="2000"
          counter
          autofocus
          hide-details="auto"
        />
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn @click="showRemarkDialog = false">取消</v-btn>
        <v-btn color="primary" :loading="savingRemark" @click="confirmRemark">保存</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-dialog v-if="imageId && canWrite" v-model="showDeleteDialog" max-width="400">
    <v-card>
      <v-card-title class="text-error">确认删除图片？</v-card-title>
      <v-card-text>
        确定要删除「{{ currentName }}」吗？将同时清理云端文件，此操作不可恢复。
      </v-card-text>
      <v-card-actions>
        <v-spacer />
        <v-btn :disabled="deleting" @click="showDeleteDialog = false">取消</v-btn>
        <v-btn color="error" variant="flat" :loading="deleting" @click="confirmDelete">删除</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <OssProcessDialog
    v-if="imageId"
    v-model="showOssConfig"
    :image-url="imageUrl"
    :image-name="currentName"
  />

  <v-snackbar v-model="snack.show" :color="snack.color" :timeout="2500" location="top">
    {{ snack.text }}
  </v-snackbar>

  <img
    ref="viewerImageRef"
    :src="imageUrl"
    :alt="currentName"
    class="viewer-source"
  />
</template>

<script setup lang="ts">
import Viewer from 'viewerjs'
import 'viewerjs/dist/viewer.css'
import { computed, onBeforeUnmount, reactive, ref, watch } from 'vue'
import OssProcessDialog from './OssProcessDialog.vue'
import AddBookmarkDialog from './AddBookmarkDialog.vue'
import { server } from '../../server'
import { useMainStore } from '../../store/mainStore'
import { formatFileSize, formatDate } from '../../utils/format'
import { downloadUrl } from '../../utils/download'
import { copyText } from '../../utils/clipboard'

interface TagItem {
  id: number
  name: string
}

const props = withDefaults(defineProps<{
  modelValue: boolean
  imageUrl: string
  imageName: string
  imageId?: number
  imageSize?: number
  imageDate?: string
  imageRemark?: string
  allTags?: TagItem[]
}>(), {
  imageId: 0,
  imageSize: 0,
  imageDate: '',
  imageRemark: '',
  allTags: () => []
})

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void
  (e: 'renamed', newName: string): void
  (e: 'remarkUpdated', remark: string): void
  (e: 'deleted', id: number): void
  (e: 'tagChanged'): void
}>()

const mainStore = useMainStore()
const canWrite = computed(() => mainStore.canWriteWorkspace)

const currentName = ref(props.imageName)
const currentRemark = ref(props.imageRemark)
const imageTags = ref<TagItem[]>([])
const internalAllTags = ref<TagItem[]>([])
const showOssConfig = ref(false)
const showBookmarkDialog = ref(false)
const isBookmarked = ref(false)
const showRenameDialog = ref(false)
const renameValue = ref('')
const renaming = ref(false)
const showRemarkDialog = ref(false)
const remarkValue = ref('')
const savingRemark = ref(false)
const showDeleteDialog = ref(false)
const deleting = ref(false)
const snack = reactive({ show: false, text: '', color: 'success' })
const viewerImageRef = ref<HTMLImageElement | null>(null)
let imageViewer: Viewer | null = null

const showTip = (text: string, color = 'success') => {
  snack.text = text
  snack.color = color
  snack.show = true
}

const effectiveAllTags = computed(() =>
  props.allTags.length > 0 ? props.allTags : internalAllTags.value
)

watch(() => props.imageName, (n) => { currentName.value = n })
watch(() => props.imageRemark, (r) => { currentRemark.value = r })

watch(() => props.modelValue, async (open) => {
  if (!open || !props.imageId) return
  void loadImageTags()
  if (props.allTags.length === 0) {
    server.image_bed.listTags.query().then((tags: TagItem[]) => {
      internalAllTags.value = tags as TagItem[]
    }).catch(() => {})
  }
  try {
    const result = await server.bookmark.isBookmarked.query({ type: 'image', ref_id: String(props.imageId) })
    isBookmarked.value = result.bookmarked
  } catch { /* ignore */ }
})

const close = () => emit('update:modelValue', false)


const destroyImageViewer = () => {
  imageViewer?.destroy()
  imageViewer = null
}

const openViewer = () => {
  if (!viewerImageRef.value) return
  destroyImageViewer()
  imageViewer = new Viewer(viewerImageRef.value, {
    backdrop: true, button: true, keyboard: true, loop: false,
    movable: true, navbar: false, rotatable: false, scalable: false,
    title: () => currentName.value,
    toolbar: true, transition: true, zIndex: 2400, zoomable: true,
    hidden: () => { destroyImageViewer() }
  })
  imageViewer.show()
}

const loadImageTags = async () => {
  if (!props.imageId) return
  try {
    imageTags.value = await server.image_bed.getImageTags.query({ image_id: props.imageId }) as TagItem[]
  } catch { /* ignore */ }
}

const isTagged = (tagId: number) => imageTags.value.some((t) => t.id === tagId)

const toggleTag = async (tag: TagItem) => {
  if (!props.imageId || !canWrite.value) return
  try {
    if (isTagged(tag.id)) {
      await server.image_bed.removeTagFromImage.mutate({ image_id: props.imageId, tag_id: tag.id })
    } else {
      await server.image_bed.addTagToImage.mutate({ image_id: props.imageId, tag_id: tag.id })
    }
    await loadImageTags()
    emit('tagChanged')
  } catch (err: any) {
    showTip(err?.message || '更新标签失败', 'error')
  }
}

const removeTag = async (tagId: number) => {
  if (!props.imageId || !canWrite.value) return
  try {
    await server.image_bed.removeTagFromImage.mutate({ image_id: props.imageId, tag_id: tagId })
    await loadImageTags()
    emit('tagChanged')
  } catch (err: any) {
    showTip(err?.message || '移除标签失败', 'error')
  }
}

const startRename = () => {
  renameValue.value = currentName.value
  showRenameDialog.value = true
}

const confirmRename = async () => {
  const name = renameValue.value.trim()
  if (!name || !props.imageId) return
  renaming.value = true
  try {
    await server.image_bed.rename.mutate({ id: props.imageId, name })
    currentName.value = name
    showRenameDialog.value = false
    emit('renamed', name)
    showTip('已重命名')
  } catch (err: any) {
    showTip(err?.message || '重命名失败', 'error')
  } finally {
    renaming.value = false
  }
}

const startRemark = () => {
  remarkValue.value = currentRemark.value
  showRemarkDialog.value = true
}

const confirmRemark = async () => {
  if (!props.imageId) return
  savingRemark.value = true
  try {
    const remark = remarkValue.value.trim()
    await server.image_bed.updateRemark.mutate({ id: props.imageId, remark })
    currentRemark.value = remark
    showRemarkDialog.value = false
    emit('remarkUpdated', remark)
    showTip('备注已保存')
  } catch (err: any) {
    showTip(err?.message || '保存备注失败', 'error')
  } finally {
    savingRemark.value = false
  }
}

const confirmDelete = async () => {
  if (!props.imageId) return
  deleting.value = true
  try {
    await server.image_bed.delete.mutate({ id: props.imageId })
    showDeleteDialog.value = false
    emit('deleted', props.imageId)
    close()
  } catch (err: any) {
    showTip(err?.message || '删除失败', 'error')
  } finally {
    deleting.value = false
  }
}

const download = () => {
  downloadUrl(props.imageUrl)
}

const copyUrl = async () => {
  const ok = await copyText(props.imageUrl)
  showTip(ok ? '已复制图片链接' : '复制失败', ok ? 'success' : 'error')
}

const copyMarkdown = async () => {
  const ok = await copyText(`![${currentName.value}](${props.imageUrl})`)
  showTip(ok ? '已复制 Markdown' : '复制失败', ok ? 'success' : 'error')
}

onBeforeUnmount(() => {
  destroyImageViewer()
})
</script>

<style scoped>
.preview-dialog {
  overflow: hidden;
}

.preview-header {
  display: flex;
  align-items: flex-start;
  justify-content: space-between;
  gap: 16px;
  padding-bottom: 0;
}

.preview-header__meta {
  min-width: 0;
}

.preview-title {
  font-size: 18px;
  font-weight: 700;
  line-height: 1.4;
  word-break: break-word;
}

.preview-subtitle {
  margin-top: 4px;
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.preview-content {
  padding-top: 16px;
}

.preview-remark {
  display: flex;
  align-items: flex-start;
  margin-top: 12px;
  padding: 10px 12px;
  border-radius: 8px;
  background: rgba(var(--v-theme-on-surface), 0.04);
  font-size: 13px;
  line-height: 1.5;
  white-space: pre-wrap;
  word-break: break-word;
}

.preview-tags {
  display: flex;
  flex-wrap: wrap;
  gap: 8px;
  margin-top: 12px;
}

.preview-image {
  cursor: zoom-in;
  background: rgba(var(--v-theme-on-surface), 0.04);
}

.preview-actions {
  flex-wrap: wrap;
  gap: 8px;
  padding: 0 24px 24px;
}

.viewer-source {
  position: fixed;
  width: 1px;
  height: 1px;
  opacity: 0;
  pointer-events: none;
  left: -9999px;
  top: -9999px;
}

@media (max-width: 760px) {
  .preview-actions {
    padding: 0 16px 16px;
  }
}
</style>
