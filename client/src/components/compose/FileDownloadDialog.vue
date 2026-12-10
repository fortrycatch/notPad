<template>
  <v-dialog
    :model-value="modelValue"
    max-width="480"
    @update:model-value="emit('update:modelValue', $event)"
  >
    <v-card class="file-dialog">
      <v-card-title class="file-header">
        <v-avatar size="48" color="surface-variant" variant="flat" rounded="lg">
          <v-icon size="24">{{ fileIcon }}</v-icon>
        </v-avatar>
        <div class="file-header__meta">
          <div class="file-name">{{ fileName }}</div>
          <div v-if="fileSize > 0" class="file-meta-line">{{ formatFileSize(fileSize) }}</div>
        </div>
        <v-btn icon="mdi-close" variant="text" @click="close" />
      </v-card-title>

      <v-card-text v-if="!canDownload && !loadingMeta" class="text-body-2 text-medium-emphasis pa-6 text-center">
        暂无可用的下载链接
      </v-card-text>
      <v-card-text v-else-if="loadingMeta && !canDownload" class="d-flex align-center justify-center pa-6">
        <v-progress-circular indeterminate color="primary" size="28" />
        <span class="ml-3 text-body-2 text-medium-emphasis">正在获取文件信息...</span>
      </v-card-text>

      <v-card-actions class="file-actions">
        <v-btn
          color="primary"
          prepend-icon="mdi-download"
          :loading="downloading"
          :disabled="!canDownload"
          @click="download"
        >
          下载
        </v-btn>
        <v-btn
          prepend-icon="mdi-link-variant"
          :disabled="!effectivePublicUrl"
          @click="copyUrl"
        >
          复制链接
        </v-btn>
        <v-spacer />
        <v-btn variant="text" @click="close">关闭</v-btn>
      </v-card-actions>
    </v-card>
  </v-dialog>

  <v-snackbar v-model="snackShow" :color="snackColor" :timeout="2000" location="top">
    {{ snackText }}
  </v-snackbar>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { server } from '../../server'
import { formatFileSize, getFileIcon } from '../../utils/format'
import { downloadUrl, triggerDirectDownload } from '../../utils/download'
import { copyText } from '../../utils/clipboard'

const props = withDefaults(defineProps<{
  modelValue: boolean
  fileName: string
  fileUrl?: string
  fileId?: number
  fileSize?: number
  mimeType?: string
}>(), {
  fileUrl: '',
  fileId: 0,
  fileSize: 0,
  mimeType: ''
})

const emit = defineEmits<{
  (e: 'update:modelValue', value: boolean): void
}>()

const close = () => emit('update:modelValue', false)

const fileIcon = computed(() => getFileIcon(props.mimeType))
const downloading = ref(false)
const loadingMeta = ref(false)
const resolvedPublicUrl = ref('')

const effectivePublicUrl = computed(() => props.fileUrl || resolvedPublicUrl.value)
const canDownload = computed(() => Boolean((props.fileId && props.fileId > 0) || effectivePublicUrl.value))

const snackShow = ref(false)
const snackText = ref('')
const snackColor = ref('success')

const showTip = (text: string, color = 'success') => {
  snackText.value = text
  snackColor.value = color
  snackShow.value = true
}

watch(
  [() => props.modelValue, () => props.fileId, () => props.fileUrl],
  async ([open, fileId, fileUrl]) => {
    resolvedPublicUrl.value = ''
    if (!open || !fileId || fileId <= 0 || fileUrl) return
    loadingMeta.value = true
    try {
      const result = await server.file_drive.getDownloadUrl.query({ file_id: fileId })
      if (props.modelValue && props.fileId === fileId) {
        resolvedPublicUrl.value = result.public_url || ''
      }
    } catch {
      /* ignore - download button will still report error if clicked */
    } finally {
      loadingMeta.value = false
    }
  }
)

const download = async () => {
  if (downloading.value) return

  if (props.fileId && props.fileId > 0) {
    downloading.value = true
    try {
      const result = await server.file_drive.getDownloadUrl.query({ file_id: props.fileId })
      if (!resolvedPublicUrl.value && result.public_url) {
        resolvedPublicUrl.value = result.public_url
      }
      triggerDirectDownload(result.url)
      return
    } catch (error: any) {
      if (error?.data?.code === 'NOT_FOUND' && effectivePublicUrl.value) {
        downloadUrl(effectivePublicUrl.value)
        return
      }
      showTip(error?.message || '获取下载链接失败', 'error')
      return
    } finally {
      downloading.value = false
    }
  }

  if (!effectivePublicUrl.value) return
  downloadUrl(effectivePublicUrl.value)
}

const copyUrl = async () => {
  if (!effectivePublicUrl.value) return
  const ok = await copyText(effectivePublicUrl.value)
  showTip(ok ? '链接已复制' : '复制失败', ok ? 'success' : 'error')
}
</script>

<style scoped>
.file-header {
  display: flex;
  align-items: center;
  gap: 14px;
}

.file-header__meta {
  flex: 1;
  min-width: 0;
}

.file-name {
  font-size: 17px;
  font-weight: 600;
  word-break: break-word;
}

.file-meta-line {
  margin-top: 2px;
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.file-actions {
  flex-wrap: wrap;
  gap: 8px;
  padding: 0 24px 24px;
}
</style>
