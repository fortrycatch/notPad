<template>
  <v-container class="py-8" fluid>
    <v-btn variant="text" prepend-icon="mdi-arrow-left" to="/group" class="mb-4">返回群组列表</v-btn>

    <v-card v-if="loading" class="d-flex align-center justify-center py-12">
      <v-progress-circular indeterminate color="primary" />
    </v-card>

    <template v-else-if="group">
      <v-row>
        <v-col cols="12" md="5">
          <v-card variant="elevated" elevation="1">
            <v-card-item>
              <v-card-title>群组信息</v-card-title>
              <template #append>
                <v-btn
                  icon="mdi-swap-horizontal"
                  variant="text"
                  color="primary"
                  size="small"
                  @click="switchTo"
                />
              </template>
            </v-card-item>
            <v-divider />
            <v-card-text>
              <div class="d-flex flex-column align-center mb-4">
                <v-avatar size="80" :color="groupAvatar ? undefined : 'primary'" variant="tonal" class="cursor-pointer" @click="canEdit && (avatarPicker = true)">
                  <v-img v-if="groupAvatar" :src="withOssImageResize(groupAvatar, 200)" />
                  <v-icon v-else size="36">mdi-account-group</v-icon>
                </v-avatar>
                <v-btn v-if="canEdit" variant="text" size="small" class="mt-1" @click="avatarPicker = true">更换头像</v-btn>
              </div>
              <v-text-field
                v-model="editName"
                label="名称"
                variant="outlined"
                density="comfortable"
                class="mb-4"
                :disabled="!canEdit"
              />
              <v-textarea
                v-model="editDesc"
                label="描述"
                variant="outlined"
                density="comfortable"
                rows="3"
                :disabled="!canEdit"
              />
              <div v-if="canEdit" class="d-flex justify-end mt-2">
                <v-btn color="primary" variant="flat" :loading="saving" @click="saveInfo">保存</v-btn>
              </div>
            </v-card-text>
          </v-card>

          <UsageStatsCard
            v-if="mainStore.activeGroupId === groupId"
            variant="group"
            class="mt-4"
            @reloaded="msg('已重新统计')"
            @error="(m) => msg(m, 'error')"
          />

          <v-card v-if="isAdmin" variant="elevated" elevation="1" class="mt-4">
            <v-card-item>
              <v-card-title>邀请</v-card-title>
            </v-card-item>
            <v-divider />
            <v-card-text>
              <v-text-field
                v-model="inviteUserId"
                label="用户ID（直接邀请）"
                variant="outlined"
                density="comfortable"
                class="mb-2"
                hide-details
              />
              <v-select
                v-model="inviteRole"
                :items="assignableRoles"
                label="角色"
                variant="outlined"
                density="comfortable"
                class="mb-2"
                hide-details
              />
              <div class="d-flex ga-2 mt-2">
                <v-btn color="primary" variant="flat" size="small" :loading="inviting" @click="inviteUser">邀请用户</v-btn>
                <v-btn color="secondary" variant="tonal" size="small" :loading="generatingLink" @click="generateLink">生成邀请链接</v-btn>
              </div>
              <v-alert v-if="inviteLink" type="success" variant="tonal" class="mt-3" density="compact" closable>
                <div class="text-caption mb-1">邀请链接（点击复制发送给对方）:</div>
                <div class="text-body-2 text-truncate mb-2" style="font-family: monospace">{{ joinUrl(inviteLink) }}</div>
                <div class="d-flex ga-2 flex-wrap">
                  <v-btn size="x-small" color="success" variant="flat" prepend-icon="mdi-link-variant" @click="copyInvite(joinUrl(inviteLink), '邀请链接')">
                    复制链接
                  </v-btn>
                  <v-btn size="x-small" variant="tonal" prepend-icon="mdi-content-copy" @click="copyInvite(inviteLink, '邀请码')">
                    复制邀请码
                  </v-btn>
                </div>
              </v-alert>
            </v-card-text>
          </v-card>

          <v-card v-if="isAdmin" variant="elevated" elevation="1" class="mt-4">
            <v-card-item>
              <v-card-title>邀请码管理</v-card-title>
              <template #append>
                <v-btn icon="mdi-refresh" variant="text" size="small" @click="loadInviteCodes" />
              </template>
            </v-card-item>
            <v-divider />
            <v-card-text v-if="codesLoading" class="d-flex justify-center py-6">
              <v-progress-circular indeterminate color="primary" size="24" />
            </v-card-text>
            <v-list v-else-if="inviteCodes.length > 0" density="compact" class="py-0" bg-color="transparent">
              <template v-for="(c, i) in inviteCodes" :key="c.id">
                <v-divider v-if="i > 0" />
                <v-list-item>
                  <v-list-item-title class="text-body-2 font-weight-medium" style="font-family: monospace">
                    {{ c.invite_code }}
                  </v-list-item-title>
                  <v-list-item-subtitle class="d-flex align-center ga-1 flex-wrap">
                    <v-chip :color="codeStatusColor(c)" size="x-small" variant="tonal" label>
                      {{ codeStatusLabel(c) }}
                    </v-chip>
                    <v-chip size="x-small" variant="outlined" label>{{ roleLabel(c.role) }}</v-chip>
                    <span v-if="c.expires_at" class="text-caption">
                      {{ new Date(c.expires_at).toLocaleString() }}
                    </span>
                  </v-list-item-subtitle>
                  <template #append>
                    <div class="d-flex align-center">
                      <v-btn
                        v-if="!c.used_at && !(c.expires_at && new Date(c.expires_at) < new Date())"
                        icon="mdi-link-variant"
                        variant="text"
                        size="small"
                        color="primary"
                        title="复制邀请链接"
                        @click="copyInvite(joinUrl(c.invite_code), '邀请链接')"
                      />
                      <v-btn
                        v-if="!c.used_at"
                        icon="mdi-delete-outline"
                        variant="text"
                        size="small"
                        color="error"
                        title="撤销邀请码"
                        @click="revokeCode(c.id)"
                      />
                    </div>
                  </template>
                </v-list-item>
              </template>
            </v-list>
            <v-card-text v-else class="text-center text-medium-emphasis py-6">
              暂无邀请码
            </v-card-text>
          </v-card>

          <v-card v-if="isOwner" variant="elevated" elevation="1" class="mt-4">
            <v-card-item>
              <v-card-title class="text-error">危险区域</v-card-title>
            </v-card-item>
            <v-divider />
            <v-card-text class="d-flex ga-3 flex-wrap">
              <v-btn
                v-if="transferCandidates.length > 0"
                color="warning"
                variant="tonal"
                prepend-icon="mdi-account-switch"
                @click="openTransferDialog"
              >
                转移所有权
              </v-btn>
              <v-btn color="error" variant="flat" :loading="deleting" @click="deleteDialog = true">删除群组</v-btn>
            </v-card-text>
          </v-card>

          <v-card v-else variant="elevated" elevation="1" class="mt-4">
            <v-card-item>
              <v-card-title>成员操作</v-card-title>
            </v-card-item>
            <v-divider />
            <v-card-text>
              <v-btn color="error" variant="tonal" prepend-icon="mdi-exit-to-app" @click="leaveDialog = true">
                退出群组
              </v-btn>
            </v-card-text>
          </v-card>
        </v-col>

        <v-col cols="12" md="7">
          <v-card variant="elevated" elevation="1">
            <v-card-item>
              <v-card-title>成员 ({{ members.length }})</v-card-title>
            </v-card-item>
            <v-divider />
            <v-list lines="two" class="py-0" bg-color="transparent">
              <template v-for="(m, i) in members" :key="m.user_id">
                <v-divider v-if="i > 0" />
                <v-list-item>
                  <template #prepend>
                    <v-avatar :color="memberAvatar(m) ? undefined : roleColor(m.role)" variant="tonal" size="36">
                      <v-img v-if="memberAvatar(m)" :src="withOssImageResize(memberAvatar(m), 100)" />
                      <v-icon v-else size="18">mdi-account</v-icon>
                    </v-avatar>
                  </template>
                  <v-list-item-title>{{ m.user_name || m.user_id }}</v-list-item-title>
                  <v-list-item-subtitle>
                    <v-chip :color="roleColor(m.role)" size="x-small" variant="tonal" label>
                      {{ roleLabel(m.role) }}
                    </v-chip>
                    {{ m.user_email || '' }}
                  </v-list-item-subtitle>
                  <template #append>
                    <div v-if="canManageMember(m)" class="d-flex align-center">
                      <v-menu>
                        <template #activator="{ props }">
                          <v-btn v-bind="props" icon="mdi-account-cog" variant="text" size="small" />
                        </template>
                        <v-list density="compact" min-width="140">
                          <v-list-item
                            v-for="r in assignableRoles"
                            :key="r.value"
                            :title="r.title"
                            :active="m.role === r.value"
                            @click="changeRole(m.user_id, r.value)"
                          />
                        </v-list>
                      </v-menu>
                      <v-btn
                        icon="mdi-account-remove"
                        variant="text"
                        size="small"
                        color="error"
                        title="移出成员"
                        @click="askRemoveMember(m)"
                      />
                    </div>
                  </template>
                </v-list-item>
              </template>
            </v-list>
          </v-card>
        </v-col>
      </v-row>
    </template>

    <v-dialog v-model="removeMemberDialog" max-width="400" scrim-opacity="0.32">
      <v-card>
        <v-card-item>
          <v-card-title class="text-error">确认移出成员？</v-card-title>
          <v-card-subtitle class="text-wrap">
            确定要将「{{ removingMemberTarget?.user_name || removingMemberTarget?.user_id }}」移出群组吗？
          </v-card-subtitle>
        </v-card-item>
        <v-divider />
        <v-card-actions class="px-4 py-3">
          <v-spacer />
          <v-btn variant="text" :disabled="removingMember" @click="removeMemberDialog = false">取消</v-btn>
          <v-btn color="error" variant="flat" :loading="removingMember" @click="confirmRemoveMember">移出</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-dialog v-model="leaveDialog" max-width="400" scrim-opacity="0.32">
      <v-card>
        <v-card-item>
          <v-card-title class="text-error">确认退出群组？</v-card-title>
          <v-card-subtitle class="text-wrap">
            退出「{{ group?.name }}」后将无法访问该群组的数据与群聊，需重新受邀才能加入。
          </v-card-subtitle>
        </v-card-item>
        <v-divider />
        <v-card-actions class="px-4 py-3">
          <v-spacer />
          <v-btn variant="text" :disabled="leaving" @click="leaveDialog = false">取消</v-btn>
          <v-btn color="error" variant="flat" :loading="leaving" @click="confirmLeave">退出</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-dialog v-model="transferDialog" max-width="440" scrim-opacity="0.32">
      <v-card>
        <v-card-item>
          <v-card-title>转移群组所有权</v-card-title>
          <v-card-subtitle class="text-wrap">
            转移后对方将成为新所有者，你的角色将变为管理员。
          </v-card-subtitle>
        </v-card-item>
        <v-divider />
        <v-card-text>
          <v-select
            v-model="transferTargetUserId"
            :items="transferCandidates"
            item-title="label"
            item-value="userId"
            label="选择新所有者"
            variant="outlined"
            density="comfortable"
            hide-details
          />
        </v-card-text>
        <v-divider />
        <v-card-actions class="px-4 py-3">
          <v-spacer />
          <v-btn variant="text" :disabled="transferring" @click="transferDialog = false">取消</v-btn>
          <v-btn
            color="warning"
            variant="flat"
            :loading="transferring"
            :disabled="!transferTargetUserId"
            @click="confirmTransferOwnership"
          >
            确认转移
          </v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-dialog v-model="deleteDialog" max-width="400" scrim-opacity="0.32">
      <v-card>
        <v-card-item>
          <v-card-title class="text-error">确认删除群组？</v-card-title>
          <v-card-subtitle class="text-wrap">此操作不可恢复，群组内所有成员关系将被解除。</v-card-subtitle>
        </v-card-item>
        <v-divider />
        <v-card-actions class="px-4 py-3">
          <v-spacer />
          <v-btn variant="text" @click="deleteDialog = false">取消</v-btn>
          <v-btn color="error" variant="flat" :loading="deleting" @click="deleteGroup">删除</v-btn>
        </v-card-actions>
      </v-card>
    </v-dialog>

    <v-snackbar v-model="snack.show" :color="snack.color" :timeout="3000">
      {{ snack.text }}
    </v-snackbar>

    <ImagePickerDialog v-model="avatarPicker" :current-url="groupAvatar" @select="saveAvatar" />
  </v-container>
</template>

<script setup lang="ts">
import { ref, reactive, computed, onMounted, watch } from 'vue';
import { useRoute, useRouter } from 'vue-router';
import { server } from '../../server';
import { useMainStore } from '../../store/mainStore';
import ImagePickerDialog from '../../components/compose/ImagePickerDialog.vue';
import UsageStatsCard from '../../components/compose/UsageStatsCard.vue';
import { withOssImageResize } from '../../utils/assetUrl';
import { copyText } from '../../utils/clipboard';

const route = useRoute();
const router = useRouter();
const mainStore = useMainStore();
const groupId = computed(() => route.params.id as string);

type MemberItem = {
  user_id: string; role: string; user_name?: string; user_email?: string; user_meta?: Record<string, unknown>;
};

const group = ref<{ id: string; name: string; description: string; role: string; meta?: Record<string, unknown> } | null>(null);
const members = ref<MemberItem[]>([]);
const loading = ref(true);
const saving = ref(false);
const inviting = ref(false);
const generatingLink = ref(false);
const deleting = ref(false);
const deleteDialog = ref(false);
const removeMemberDialog = ref(false);
const removingMember = ref(false);
const removingMemberTarget = ref<MemberItem | null>(null);
const leaveDialog = ref(false);
const leaving = ref(false);
const transferDialog = ref(false);
const transferring = ref(false);
const transferTargetUserId = ref('');
const editName = ref('');
const editDesc = ref('');
const inviteUserId = ref('');
const inviteRole = ref('editor');
const inviteLink = ref('');
const inviteCodes = ref<any[]>([]);
const codesLoading = ref(false);
const snack = reactive({ show: false, text: '', color: 'success' });
const avatarPicker = ref(false);
const groupAvatar = computed(() => (group.value?.meta?.avatar as string) || '');

const roleOrder: Record<string, number> = { owner: 0, admin: 1, editor: 2, viewer: 3 };
const isOwner = computed(() => group.value?.role === 'owner');
const isAdmin = computed(() => ['owner', 'admin'].includes(group.value?.role ?? ''));
const canEdit = computed(() => isAdmin.value);

const assignableRoles = computed(() => {
  const roles = [
    { title: '编辑者', value: 'editor' },
    { title: '只读', value: 'viewer' },
  ];
  if (isOwner.value) {
    roles.unshift({ title: '管理员', value: 'admin' });
  }
  return roles;
});

const transferCandidates = computed(() =>
  members.value
    .filter((m) => m.role !== 'owner')
    .map((m) => ({
      userId: m.user_id,
      label: `${m.user_name || m.user_id} (${roleLabel(m.role)})`,
    }))
);

function joinUrl(code: string) {
  return `${window.location.origin}/group/join/${encodeURIComponent(code)}`;
}

async function copyInvite(text: string, label: string) {
  const ok = await copyText(text);
  msg(ok ? `已复制${label}` : '复制失败', ok ? 'success' : 'error');
}

function canManageMember(m: MemberItem): boolean {
  const myRole = group.value?.role;
  if (!myRole || !isAdmin.value) return false;
  return (roleOrder[myRole] ?? 99) < (roleOrder[m.role] ?? 99);
}

function memberAvatar(m: MemberItem): string {
  if (!m.user_meta) return '';
  return (m.user_meta.avatar as string) || '';
}

function roleColor(role: string) {
  return { owner: 'error', admin: 'warning', editor: 'primary', viewer: 'info' }[role] ?? 'default';
}
function roleLabel(role: string) {
  return { owner: '所有者', admin: '管理员', editor: '编辑者', viewer: '只读' }[role] ?? role;
}

function msg(text: string, color = 'success') {
  snack.text = text; snack.color = color; snack.show = true;
}

function switchTo() {
  mainStore.switchGroup(groupId.value);
  msg('已切换到该群组空间');
}

async function saveAvatar(url: string) {
  try {
    await server.group.updateMeta.mutate({ groupId: groupId.value, meta: { avatar: url } });
    if (group.value) group.value.meta = { ...group.value.meta, avatar: url };
    const groups = await server.group.list.query();
    mainStore.setGroups(groups.map(g => ({ id: g.id, name: g.name, role: g.role, avatar: (g as any).meta?.avatar, primaryColor: (g as any).meta?.primaryColor })));
    msg(url ? '头像已更新' : '头像已清除');
  } catch (e: any) {
    msg(e.message || '保存失败', 'error');
  }
}

async function load() {
  const gid = groupId.value;
  if (!gid) return;
  loading.value = true;
  inviteLink.value = '';
  inviteCodes.value = [];
  try {
    const [g, m] = await Promise.all([
      server.group.getById.query(gid),
      server.group.listMembers.query(gid),
    ]);
    if (groupId.value !== gid) return;
    group.value = { ...(g as any) };
    members.value = m as MemberItem[];
    editName.value = g.name ?? '';
    editDesc.value = g.description ?? '';
    if (['owner', 'admin'].includes((g as any).role)) loadInviteCodes();
  } catch (e: any) {
    if (groupId.value !== gid) return;
    msg(e.message || '加载失败', 'error');
  } finally {
    if (groupId.value === gid) loading.value = false;
  }
}

async function saveInfo() {
  saving.value = true;
  try {
    await server.group.update.mutate({ groupId: groupId.value, name: editName.value, description: editDesc.value });
    msg('已保存');
    group.value = { ...group.value!, name: editName.value, description: editDesc.value };
    const groups = await server.group.list.query();
    mainStore.setGroups(groups.map(g => ({ id: g.id, name: g.name, role: g.role, avatar: (g as any).meta?.avatar, primaryColor: (g as any).meta?.primaryColor })));
  } catch (e: any) {
    msg(e.message || '保存失败', 'error');
  } finally {
    saving.value = false;
  }
}

async function inviteUser() {
  if (!inviteUserId.value.trim()) return;
  inviting.value = true;
  try {
    await server.group.inviteUser.mutate({
      groupId: groupId.value, userId: inviteUserId.value.trim(), role: inviteRole.value as any,
    });
    msg('邀请已发送');
    inviteUserId.value = '';
  } catch (e: any) {
    msg(e.message || '邀请失败', 'error');
  } finally {
    inviting.value = false;
  }
}

async function generateLink() {
  generatingLink.value = true;
  try {
    const inv = await server.group.createInviteLink.mutate({
      groupId: groupId.value, role: inviteRole.value as any, expiresInHours: 72,
    });
    inviteLink.value = inv.invite_code ?? '';
    await loadInviteCodes();
  } catch (e: any) {
    msg(e.message || '生成失败', 'error');
  } finally {
    generatingLink.value = false;
  }
}

function codeStatusColor(c: any): string {
  if (c.used_at) return 'default';
  if (c.expires_at && new Date(c.expires_at) < new Date()) return 'warning';
  return 'success';
}

function codeStatusLabel(c: any): string {
  if (c.used_at) return '已使用';
  if (c.expires_at && new Date(c.expires_at) < new Date()) return '已过期';
  return '有效';
}

async function loadInviteCodes() {
  codesLoading.value = true;
  try {
    inviteCodes.value = await server.group.listInviteCodes.query(groupId.value);
  } catch { /* noop */ } finally {
    codesLoading.value = false;
  }
}

async function revokeCode(id: string) {
  try {
    await server.group.removeInvite.mutate(id);
    msg('邀请码已撤销');
    await loadInviteCodes();
  } catch (e: any) {
    msg(e.message || '操作失败', 'error');
  }
}

async function changeRole(userId: string, role: string) {
  try {
    await server.group.updateMemberRole.mutate({ groupId: groupId.value, userId, role: role as any });
    msg('角色已更新');
    await load();
  } catch (e: any) {
    msg(e.message || '操作失败', 'error');
  }
}

function askRemoveMember(m: MemberItem) {
  removingMemberTarget.value = m;
  removeMemberDialog.value = true;
}

async function confirmRemoveMember() {
  if (!removingMemberTarget.value) return;
  removingMember.value = true;
  try {
    await server.group.removeMember.mutate({ groupId: groupId.value, userId: removingMemberTarget.value.user_id });
    removeMemberDialog.value = false;
    removingMemberTarget.value = null;
    msg('成员已移除');
    await load();
  } catch (e: any) {
    msg(e.message || '操作失败', 'error');
  } finally {
    removingMember.value = false;
  }
}

async function confirmLeave() {
  const gid = groupId.value;
  leaving.value = true;
  try {
    await server.group.leave.mutate(gid);
    mainStore.setGroups(mainStore.groups.filter(g => g.id !== gid));
    if (mainStore.activeGroupId === gid) mainStore.switchGroup(null);
    leaveDialog.value = false;
    msg('已退出群组');
    router.push('/group');
  } catch (e: any) {
    msg(e.message || '退出失败', 'error');
  } finally {
    leaving.value = false;
  }
}

function openTransferDialog() {
  transferTargetUserId.value = transferCandidates.value[0]?.userId ?? '';
  transferDialog.value = true;
}

async function confirmTransferOwnership() {
  if (!transferTargetUserId.value) return;
  transferring.value = true;
  try {
    await server.group.transferOwnership.mutate({
      groupId: groupId.value,
      newOwnerId: transferTargetUserId.value,
    });
    transferDialog.value = false;
    const groups = await server.group.list.query();
    mainStore.setGroups(groups.map(g => ({
      id: g.id, name: g.name, role: g.role,
      avatar: (g as any).meta?.avatar, primaryColor: (g as any).meta?.primaryColor,
    })));
    msg('所有权已转移');
    await load();
  } catch (e: any) {
    msg(e.message || '转移失败', 'error');
  } finally {
    transferring.value = false;
  }
}

async function deleteGroup() {
  const gid = groupId.value;
  deleting.value = true;
  try {
    await server.group.delete.mutate(gid);
    deleteDialog.value = false;
    mainStore.setGroups(mainStore.groups.filter(g => g.id !== gid));
    if (mainStore.activeGroupId === gid) mainStore.switchGroup(null);
    msg('群组已删除');
    router.push('/group');
  } catch (e: any) {
    msg(e.message || '删除失败', 'error');
  } finally {
    deleting.value = false;
  }
}

watch(groupId, () => {
  void load();
});

onMounted(load);
</script>
