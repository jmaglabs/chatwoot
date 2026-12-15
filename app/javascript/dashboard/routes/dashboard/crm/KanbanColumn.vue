<script setup>
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAccount } from 'dashboard/composables/useAccount';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import Button from 'dashboard/components-next/button/Button.vue';
import { getStageConversations } from './kanbanApi';

const props = defineProps({
  stage: { type: String, default: null },
  stages: { type: Array, required: true },
  version: { type: Number, required: true },
  isMoving: Boolean,
  dragging: Boolean,
});

const emit = defineEmits(['move', 'startDrag', 'endDrag', 'dropCard']);
const { t } = useI18n();
const { accountScopedRoute } = useAccount();
const { run, isPending } = useAbortableRequest();
const conversations = ref([]);
const page = ref(0);
const count = ref(0);
const loadError = ref(false);

const otherStages = computed(() =>
  props.stages.filter(stage => stage !== props.stage)
);
const canDrop = computed(() => props.stage !== null && props.dragging);
const title = computed(() => props.stage ?? t('CRM_KANBAN.NO_STAGE'));

async function loadPage(nextPage) {
  loadError.value = false;
  try {
    const result = await run(signal =>
      getStageConversations(props.stage, nextPage, { signal })
    );
    if (!result) return;

    const rows = nextPage === 1 ? [] : conversations.value;
    const unique = new Map(rows.map(row => [row.id, row]));
    result.conversations.forEach(row => unique.set(row.id, row));
    conversations.value = [...unique.values()];
    page.value = nextPage;
    count.value = result.conversations.length ? result.count : unique.size;
  } catch {
    loadError.value = true;
  }
}

function selectStage(event, conversationId) {
  const stage = event.target.value;
  event.target.value = '';
  emit('move', { conversationId, previousStage: props.stage }, stage);
}

function handleDrag(event, conversationId) {
  if (props.isMoving || !event.dataTransfer) return;

  event.dataTransfer.effectAllowed = 'move';
  event.dataTransfer.setData('text/plain', String(conversationId));
  emit('startDrag', { conversationId, previousStage: props.stage });
}

function handleDragOver(event) {
  if (canDrop.value) event.preventDefault();
}

function handleDrop(event) {
  if (!canDrop.value) return;

  event.preventDefault();
  emit('dropCard', props.stage);
}

watch(
  () => props.version,
  () => loadPage(1),
  { immediate: true }
);
</script>

<template>
  <section
    :aria-label="title"
    :class="canDrop ? 'border-n-brand' : 'border-n-weak'"
    class="flex flex-col shrink-0 w-72 max-w-full max-h-full rounded-xl border bg-n-slate-2"
    @dragover="handleDragOver"
    @drop="handleDrop"
  >
    <header class="flex items-center justify-between gap-3 px-4 py-3">
      <h2 class="m-0 truncate text-sm font-semibold text-n-slate-12">
        {{ title }}
      </h2>
      <span v-if="page" class="shrink-0 text-xs tabular-nums text-n-slate-11">
        {{ count }}
      </span>
    </header>
    <div class="flex flex-col gap-2 overflow-y-auto px-3 pb-3">
      <article
        v-for="conversation in conversations"
        :key="conversation.id"
        :draggable="!isMoving && !!otherStages.length"
        class="flex flex-col gap-2 rounded-lg border border-n-weak bg-n-solid-1 p-3 shadow-sm"
        @dragstart="handleDrag($event, conversation.id)"
        @dragend="emit('endDrag')"
      >
        <RouterLink
          :to="
            accountScopedRoute('inbox_conversation', {
              conversation_id: conversation.id,
            })
          "
          class="truncate text-sm font-medium text-n-slate-12 hover:underline"
        >
          {{
            conversation.meta?.sender?.name ||
            t('CRM_KANBAN.NO_CONTACT', { id: conversation.id })
          }}
        </RouterLink>
        <span class="truncate text-xs text-n-slate-11">
          {{ conversation.meta?.assignee?.name || t('CRM_KANBAN.UNASSIGNED') }}
        </span>
        <select
          v-if="otherStages.length"
          :aria-label="t('CRM_KANBAN.MOVE')"
          :disabled="isMoving"
          value=""
          class="m-0 min-w-0 text-xs"
          @change="selectStage($event, conversation.id)"
        >
          <option disabled value="">{{ t('CRM_KANBAN.MOVE') }}</option>
          <option v-for="target in otherStages" :key="target" :value="target">
            {{ target }}
          </option>
        </select>
      </article>
      <p
        v-if="!isPending && !conversations.length && !loadError"
        class="m-0 py-3 text-center text-xs text-n-slate-11"
      >
        {{ t('CRM_KANBAN.EMPTY') }}
      </p>
      <p v-if="loadError" role="alert" class="m-0 text-xs text-n-ruby-11">
        {{ t('CRM_KANBAN.COLUMN_ERROR') }}
      </p>
      <Button
        v-if="isPending || loadError || conversations.length < count"
        :disabled="isPending"
        :is-loading="isPending"
        :label="t(loadError ? 'CRM_KANBAN.RETRY' : 'CRM_KANBAN.MORE')"
        color="slate"
        size="sm"
        variant="ghost"
        @click="loadPage(loadError ? 1 : page + 1)"
      />
    </div>
  </section>
</template>
