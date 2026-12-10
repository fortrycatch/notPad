<template>
  <v-card class="image-card" elevation="2" hover @click="showPreview = true">
    <v-img
      :src="thumbUrl"
      :alt="image.name"
      cover
      class="image-preview"
    >
      <template #placeholder>
        <div class="d-flex align-center justify-center fill-height">
          <v-progress-circular color="grey-lighten-5" indeterminate />
        </div>
      </template>
    </v-img>

    <v-card-text class="image-body">
      <div class="image-title text-truncate">
        {{ baseName }}
      </div>
      <div class="image-info">
        <span>{{ formatFileSize(image.size) }}</span>
        <span>{{ formatDate(image.created_at, true) }}</span>
      </div>
    </v-card-text>
  </v-card>

  <ImagePreviewDialog
    v-model="showPreview"
    :image-url="imageUrl"
    :image-name="baseName"
    :image-id="image.id"
    :image-size="image.size"
    :image-date="image.created_at"
    :image-remark="image.remark || ''"
    :all-tags="allTags"
    @renamed="(name) => emit('renamed', image.id, name)"
    @remark-updated="(remark) => emit('remarkUpdated', image.id, remark)"
    @deleted="(id) => emit('deleted', id)"
    @tag-changed="emit('tagChanged')"
  />
</template>

<script lang="ts" setup>
import { computed, ref } from 'vue'
import ImagePreviewDialog from './ImagePreviewDialog.vue'
import { formatFileSize, formatDate } from '../../utils/format'
import { resolveAssetUrl, withOssImageResize } from '../../utils/assetUrl'

interface TagItem {
  id: number
  name: string
}

const props = defineProps<{
  image: any
  allTags: TagItem[]
}>()

const emit = defineEmits<{
  (e: 'renamed', id: number, name: string): void
  (e: 'remarkUpdated', id: number, remark: string): void
  (e: 'deleted', id: number): void
  (e: 'tagChanged'): void
}>()

const imageUrl = computed(() => resolveAssetUrl(props.image.url, props.image.public_url))
const thumbUrl = computed(() => withOssImageResize(props.image.url, 640, props.image.public_url))
const showPreview = ref(false)

const baseName = computed(() => {
  const full: string = props.image.name || ''
  return full.split('/').pop() || full
})

</script>

<style scoped>
.image-card {
  height: 100%;
  display: flex;
  flex-direction: column;
  cursor: pointer;
  border-radius: 20px;
  overflow: hidden;
}

.image-preview {
  aspect-ratio: 16 / 10;
}

.image-body {
  display: grid;
  gap: 10px;
  padding: 16px 18px 10px;
}

.image-title {
  font-size: 17px;
  font-weight: 600;
  color: rgb(var(--v-theme-on-surface));
}

.image-info {
  display: flex;
  flex-wrap: wrap;
  gap: 6px 10px;
  font-size: 13px;
  color: rgb(var(--v-theme-on-surface-variant));
}

@media (max-width: 760px) {
  .image-body {
    padding-bottom: 16px;
  }
}
</style>
