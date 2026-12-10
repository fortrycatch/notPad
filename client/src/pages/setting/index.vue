<template>
  <v-container class="py-8" fluid>
    <v-card variant="elevated" elevation="1">
      <v-card-item>
        <v-card-title class="text-title-md">
          <v-icon class="mr-2" size="22">mdi-palette</v-icon>
          主题色
          <v-chip v-if="isGroup" size="small" variant="tonal" color="secondary" class="ml-2">{{ scopeLabel }}</v-chip>
        </v-card-title>
      </v-card-item>
      <v-divider />

      <v-card-text class="setting-body">
        <v-alert
          v-if="!canEditColor"
          type="info"
          variant="tonal"
          density="compact"
        >
          仅群组所有者或管理员可修改当前群组主题色
        </v-alert>

        <div class="color-presets">
          <v-tooltip
            v-for="preset in presets"
            :key="preset.value"
            location="top"
            :text="preset.label"
          >
            <template #activator="{ props: tipProps }">
              <button
                v-bind="tipProps"
                type="button"
                class="color-swatch"
                :class="{ 'color-swatch--active': selectedColor === preset.value }"
                :style="{ backgroundColor: preset.value }"
                :aria-label="preset.label"
                :disabled="!canEditColor"
                @click="pickColor(preset.value)"
              />
            </template>
          </v-tooltip>
        </div>

        <div class="custom-color-row">
          <v-text-field
            v-model="customInput"
            label="自定义色值"
            placeholder="#ff9edd"
            variant="outlined"
            density="comfortable"
            hide-details
            maxlength="7"
            :disabled="!canEditColor"
            @keydown.enter="applyCustom"
          >
            <template #prepend-inner>
              <div class="color-dot" :style="{ backgroundColor: validCustom || '#ccc' }" />
            </template>
          </v-text-field>
          <v-btn
            color="primary"
            variant="flat"
            :disabled="!canEditColor || !validCustom"
            @click="applyCustom"
          >
            应用
          </v-btn>
        </div>

        <div v-if="selectedColor" class="current-color-hint">
          当前：
          <span class="color-dot" :style="{ backgroundColor: selectedColor }" />
          <span class="current-name">{{ currentPresetName }}</span>
          <code class="current-hex">{{ selectedColor }}</code>
          <v-btn
            v-if="canEditColor && selectedColor !== DEFAULT_PRIMARY"
            variant="text"
            size="small"
            @click="resetColor"
          >
            恢复默认
          </v-btn>
        </div>
      </v-card-text>
    </v-card>

    <v-snackbar v-model="snackbar" :timeout="2500" :color="snackbarColor">
      {{ snackbarText }}
    </v-snackbar>
  </v-container>
</template>

<script setup lang="ts">
import { computed, ref, watch } from 'vue'
import { useMainStore } from '../../store/mainStore'
import { server } from '../../server'

const DEFAULT_PRIMARY = '#ff9edd'

const presets = [
  { label: '猛男粉', value: '#ff9edd' },
  { label: '胖次蓝', value: '#00a1d6' },
  { label: '早苗绿', value: '#43a047' },
  { label: '咸蛋黄', value: '#ffb300' },
  { label: '基佬紫', value: '#7b1fa2' },
  { label: '姨妈红', value: '#d32f2f' },
  { label: '高级黑', value: '#455a64' },
  { label: '原谅绿', value: '#8bc34a' },
  { label: '土豪金', value: '#c0a060' },
  { label: '橙汁儿', value: '#ff9800' },
]

const mainStore = useMainStore()
const selectedColor = ref(mainStore.primaryColor || DEFAULT_PRIMARY)
const customInput = ref('')
const snackbar = ref(false)
const snackbarText = ref('')
const snackbarColor = ref('primary')

watch(
  () => mainStore.primaryColor,
  (color) => {
    selectedColor.value = color || DEFAULT_PRIMARY
  }
)

const isGroup = computed(() => mainStore.isGroupContext)
const canEditColor = computed(() => !isGroup.value || ['owner', 'admin'].includes(mainStore.activeGroup?.role ?? ''))
const scopeLabel = computed(() => isGroup.value ? `群组「${mainStore.activeGroup?.name}」` : '个人')

const HEX_RE = /^#[0-9a-fA-F]{6}$/
const validCustom = computed(() => {
  const v = customInput.value.trim()
  return HEX_RE.test(v) ? v : ''
})

const currentPresetName = computed(() => {
  const hit = presets.find((p) => p.value.toLowerCase() === selectedColor.value.toLowerCase())
  if (hit) return hit.label
  return '自定义'
})

const toast = (msg: string, color = 'primary') => {
  snackbarText.value = msg
  snackbarColor.value = color
  snackbar.value = true
}

async function saveColor(color: string) {
  if (!canEditColor.value) return
  const prev = selectedColor.value
  selectedColor.value = color
  try {
    if (isGroup.value) {
      await server.group.updateMeta.mutate({ groupId: mainStore.activeGroupId!, meta: { primaryColor: color } })
      const groups = await server.group.list.query()
      mainStore.setGroups(groups.map(g => ({
        id: g.id, name: g.name, role: g.role,
        avatar: (g as any).meta?.avatar,
        primaryColor: (g as any).meta?.primaryColor,
      })))
    } else {
      await server.auth.updateMeta.mutate({ primaryColor: color })
      mainStore.setUserPrimaryColor(color)
    }
    toast('主题色已更新')
  } catch (err: any) {
    selectedColor.value = prev
    toast(err?.message || '主题色更新失败', 'error')
  }
}

const pickColor = (color: string) => {
  void saveColor(color)
}

const applyCustom = () => {
  if (!validCustom.value || !canEditColor.value) return
  void saveColor(validCustom.value)
  customInput.value = ''
}

async function resetColor() {
  if (!canEditColor.value) return
  const prev = selectedColor.value
  selectedColor.value = DEFAULT_PRIMARY
  try {
    if (isGroup.value) {
      await server.group.updateMeta.mutate({ groupId: mainStore.activeGroupId!, meta: { primaryColor: '' } })
      const groups = await server.group.list.query()
      mainStore.setGroups(groups.map(g => ({
        id: g.id, name: g.name, role: g.role,
        avatar: (g as any).meta?.avatar,
        primaryColor: (g as any).meta?.primaryColor,
      })))
    } else {
      await server.auth.updateMeta.mutate({ primaryColor: '' })
      mainStore.setUserPrimaryColor('')
    }
    toast('已恢复默认主题色')
  } catch (err: any) {
    selectedColor.value = prev
    toast(err?.message || '恢复默认主题色失败', 'error')
  }
}
</script>

<style scoped>
.setting-body {
  display: grid;
  gap: 20px;
}

.color-presets {
  display: flex;
  flex-wrap: wrap;
  gap: 10px;
}

.color-swatch {
  width: 40px;
  height: 40px;
  padding: 0;
  border: none;
  cursor: pointer;
  transition: outline-color 0.12s, transform 0.12s;
  outline: 2px solid transparent;
  outline-offset: 2px;
}

.color-swatch:hover:not(:disabled) {
  transform: scale(1.06);
}

.color-swatch:disabled {
  opacity: 0.45;
  cursor: not-allowed;
}

.color-swatch--active {
  outline-color: rgb(var(--v-theme-on-surface));
}

.custom-color-row {
  display: grid;
  grid-template-columns: minmax(0, 1fr) auto;
  gap: 12px;
  align-items: center;
}

.color-dot {
  display: inline-block;
  width: 18px;
  height: 18px;
  vertical-align: middle;
  margin-right: 6px;
  border: 1px solid rgba(var(--v-theme-on-surface), 0.2);
}

.current-color-hint {
  display: flex;
  align-items: center;
  flex-wrap: wrap;
  gap: 8px;
  font-size: 14px;
  color: rgb(var(--v-theme-on-surface-variant));
}

.current-name {
  font-weight: 600;
  color: rgb(var(--v-theme-on-surface));
}

.current-hex {
  font-size: 13px;
  background: rgba(var(--v-theme-on-surface), 0.06);
  padding: 2px 8px;
}
</style>
