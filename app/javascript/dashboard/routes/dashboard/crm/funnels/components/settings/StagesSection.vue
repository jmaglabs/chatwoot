<script setup>
import { ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import Draggable from 'vuedraggable';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import CrmFunnelsAPI from 'dashboard/api/crmFunnels';
import Button from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import { useFunnelFormat } from '../../composables/useFunnelFormat';
import { apiErrorMessage } from '../../composables/useFunnelBoard';
import { ROUTES } from '../../helpers/constants';

// Stages of the funnel: order (drag or arrows) and a link to edit each one.
const props = defineProps({
  funnel: { type: Object, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { kindLabel } = useFunnelFormat();

const list = ref([]);
const isSaving = ref(false);

watch(
  () => props.funnel.stages,
  stages => {
    list.value = [...(stages || [])];
  },
  { immediate: true }
);

const saveOrder = async previous => {
  isSaving.value = true;
  try {
    const { data } = await CrmFunnelsAPI.reorderStages(
      props.funnel.id,
      list.value.map(stage => stage.id)
    );
    emit('updated', { ...props.funnel, stages: data.payload });
    useAlert(t('CRM_FUNNELS.SETTINGS.STAGES.REORDERED'));
  } catch (error) {
    list.value = previous;
    useAlert(
      apiErrorMessage(error, t('CRM_FUNNELS.SETTINGS.STAGES.REORDER_ERROR'))
    );
  } finally {
    isSaving.value = false;
  }
};

const onDragChange = event => {
  if (!event.moved) return;
  const previous = [...list.value];
  const [moved] = previous.splice(event.moved.newIndex, 1);
  previous.splice(event.moved.oldIndex, 0, moved);
  saveOrder(previous);
};

const moveBy = (index, offset) => {
  const target = index + offset;
  if (target < 0 || target >= list.value.length) return;
  const previous = [...list.value];
  const next = [...list.value];
  [next[index], next[target]] = [next[target], next[index]];
  list.value = next;
  saveOrder(previous);
};

const stageRoute = stage =>
  accountScopedRoute(ROUTES.STAGE, {
    funnelId: props.funnel.id,
    stageId: stage.id,
  });
</script>

<template>
  <div class="flex flex-col gap-4">
    <div class="flex flex-wrap items-start gap-3">
      <p class="flex-1 min-w-0 text-sm text-n-slate-11 mb-0">
        {{ t('CRM_FUNNELS.SETTINGS.STAGES.DESCRIPTION') }}
      </p>
      <Button
        :label="t('CRM_FUNNELS.SETTINGS.STAGES.ADD')"
        icon="i-lucide-plus"
        size="sm"
        type="button"
        @click="
          router.push(
            accountScopedRoute(ROUTES.STAGE_NEW, { funnelId: funnel.id })
          )
        "
      />
    </div>

    <Draggable
      v-model="list"
      item-key="id"
      tag="ol"
      handle=".stage-drag-handle"
      ghost-class="opacity-40"
      :animation="150"
      :disabled="isSaving"
      class="flex flex-col m-0 list-none border divide-y rounded-xl border-n-weak divide-n-weak"
      @change="onDragChange"
    >
      <template #item="{ element, index }">
        <li class="flex items-center gap-2 px-3 py-2 bg-n-background">
          <span
            class="flex items-center justify-center rounded cursor-grab stage-drag-handle size-6 text-n-slate-10"
            :title="
              t('CRM_FUNNELS.SETTINGS.STAGES.DRAG', { name: element.name })
            "
          >
            <Icon icon="i-lucide-grip-vertical" class="size-4" />
          </span>
          <span
            class="flex-shrink-0 rounded-full size-2.5"
            :style="{ backgroundColor: element.color }"
          />
          <RouterLink
            :to="stageRoute(element)"
            class="flex-1 min-w-0 text-sm truncate text-n-slate-12 hover:underline"
          >
            {{ element.name }}
          </RouterLink>
          <span
            v-if="element.kind !== 'open'"
            class="px-1.5 py-0.5 text-xs rounded-md bg-n-alpha-2 text-n-slate-11"
          >
            {{ kindLabel(element.kind) }}
          </span>
          <Button
            icon="i-lucide-arrow-up"
            size="xs"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="isSaving || index === 0"
            :aria-label="
              t('CRM_FUNNELS.SETTINGS.STAGES.MOVE_UP', { name: element.name })
            "
            :title="
              t('CRM_FUNNELS.SETTINGS.STAGES.MOVE_UP', { name: element.name })
            "
            @click="moveBy(index, -1)"
          />
          <Button
            icon="i-lucide-arrow-down"
            size="xs"
            color="slate"
            variant="ghost"
            type="button"
            :disabled="isSaving || index === list.length - 1"
            :aria-label="
              t('CRM_FUNNELS.SETTINGS.STAGES.MOVE_DOWN', { name: element.name })
            "
            :title="
              t('CRM_FUNNELS.SETTINGS.STAGES.MOVE_DOWN', { name: element.name })
            "
            @click="moveBy(index, 1)"
          />
          <Button
            icon="i-lucide-pencil"
            size="xs"
            color="slate"
            variant="ghost"
            type="button"
            :aria-label="
              t('CRM_FUNNELS.SETTINGS.STAGES.EDIT', { name: element.name })
            "
            :title="
              t('CRM_FUNNELS.SETTINGS.STAGES.EDIT', { name: element.name })
            "
            @click="router.push(stageRoute(element))"
          />
        </li>
      </template>
    </Draggable>
  </div>
</template>
