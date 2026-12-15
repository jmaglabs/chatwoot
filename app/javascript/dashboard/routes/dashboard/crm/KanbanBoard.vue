<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAdmin } from 'dashboard/composables/useAdmin';
import { useAlert } from 'dashboard/composables';
import Button from 'dashboard/components-next/button/Button.vue';
import Spinner from 'dashboard/components-next/spinner/Spinner.vue';
import KanbanColumn from './KanbanColumn.vue';
import {
  createStageDefinition,
  DEFAULT_STAGE_KEYS,
  getStageDefinition,
  moveConversation,
  stageOptions,
} from './kanbanApi';

const { t } = useI18n();
const { accountId, accountScopedRoute } = useAccount();
const { isAdmin } = useAdmin();
const definition = ref();
const isLoading = ref(true);
const isCreating = ref(false);
const isMoving = ref(false);
const hasError = ref(false);
const draggedCard = ref(null);
const versions = ref(new Map());
const stages = computed(() => stageOptions(definition.value));
const columns = computed(() => [null, ...stages.value]);
let activeLoad = 0;

async function loadBoard() {
  activeLoad += 1;
  const loadId = activeLoad;
  definition.value = undefined;
  draggedCard.value = null;
  isLoading.value = true;
  hasError.value = false;
  try {
    const result = await getStageDefinition();
    if (activeLoad === loadId) definition.value = result;
  } catch {
    if (activeLoad === loadId) hasError.value = true;
  } finally {
    if (activeLoad === loadId) isLoading.value = false;
  }
}

async function setUpBoard() {
  const requestAccount = accountId.value;
  isCreating.value = true;
  try {
    await createStageDefinition({
      name: t('CRM_KANBAN.STAGE'),
      description: t('CRM_KANBAN.ATTRIBUTE_DESCRIPTION'),
      stages: DEFAULT_STAGE_KEYS.map(stage =>
        t(`CRM_KANBAN.DEFAULT_STAGES.${stage}`)
      ),
    });
    if (accountId.value === requestAccount) await loadBoard();
  } catch {
    if (accountId.value === requestAccount) {
      useAlert(t('CRM_KANBAN.SETUP_ERROR'));
      await loadBoard();
    }
  } finally {
    isCreating.value = false;
  }
}

async function moveCard(card, target) {
  if (
    !card ||
    !stages.value.includes(target) ||
    card.previousStage === target ||
    isMoving.value
  )
    return;

  const requestAccount = accountId.value;
  isMoving.value = true;
  try {
    await moveConversation(card.conversationId, target);
    if (accountId.value !== requestAccount) return;

    [card.previousStage, target].forEach(stage => {
      versions.value.set(stage, (versions.value.get(stage) ?? 0) + 1);
    });
  } catch {
    if (accountId.value === requestAccount) {
      useAlert(t('CRM_KANBAN.MOVE_ERROR'));
    }
  } finally {
    isMoving.value = false;
  }
}

function dropCard(stage) {
  const card = draggedCard.value;
  draggedCard.value = null;
  return moveCard(card, stage);
}

watch(accountId, loadBoard, { immediate: true });
</script>

<template>
  <main class="flex min-w-0 flex-1 flex-col overflow-hidden bg-n-background">
    <header
      class="flex items-center justify-between gap-3 border-b border-n-weak px-5 py-4"
    >
      <h1 class="m-0 text-lg font-semibold text-n-slate-12">
        {{ t('CRM_KANBAN.TITLE') }}
      </h1>
      <Button
        v-if="stages.length"
        :disabled="isLoading || isMoving"
        :label="t('CRM_KANBAN.REFRESH')"
        color="slate"
        icon="i-lucide-refresh-cw"
        size="sm"
        variant="ghost"
        @click="loadBoard"
      />
    </header>
    <div v-if="isLoading" class="flex justify-center p-8">
      <Spinner />
    </div>
    <div
      v-else-if="hasError || !stages.length"
      class="flex flex-col items-center gap-3 p-8 text-center"
    >
      <p v-if="hasError" role="alert" class="m-0 text-sm text-n-ruby-11">
        {{ t('CRM_KANBAN.SETUP_ERROR') }}
      </p>
      <Button
        v-if="hasError"
        :label="t('CRM_KANBAN.RETRY')"
        @click="loadBoard"
      />
      <template v-else>
        <p class="m-0 text-sm text-n-slate-11">
          {{
            t(
              definition
                ? 'CRM_KANBAN.INVALID_SETUP'
                : isAdmin
                  ? 'CRM_KANBAN.SETUP'
                  : 'CRM_KANBAN.ASK_ADMIN'
            )
          }}
        </p>
        <Button
          v-if="isAdmin && !definition"
          :disabled="isCreating"
          :is-loading="isCreating"
          :label="t('CRM_KANBAN.CREATE')"
          @click="setUpBoard"
        />
        <RouterLink
          v-else-if="isAdmin"
          :to="accountScopedRoute('attributes_list')"
          class="text-sm text-n-blue-11 hover:underline"
        >
          {{ t('SIDEBAR.CUSTOM_ATTRIBUTES') }}
        </RouterLink>
      </template>
    </div>
    <div v-else class="flex min-h-0 flex-1 items-start gap-3 overflow-auto p-4">
      <KanbanColumn
        v-for="stage in columns"
        :key="JSON.stringify([accountId, stage])"
        :stage="stage"
        :stages="stages"
        :version="versions.get(stage) ?? 0"
        :dragging="!!draggedCard && draggedCard.previousStage !== stage"
        :is-moving="isMoving"
        @start-drag="draggedCard = $event"
        @end-drag="draggedCard = null"
        @drop-card="dropCard"
        @move="moveCard"
      />
    </div>
  </main>
</template>
