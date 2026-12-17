<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { vOnClickOutside } from '@vueuse/components';

import Button from 'dashboard/components-next/button/Button.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import DropdownMenu from 'dashboard/components-next/dropdown-menu/DropdownMenu.vue';
import WhatsappFlowStatusBadge from './components/WhatsappFlowStatusBadge.vue';
import { DEPRECATABLE_STATUSES } from './components/helpers';

// One Flow in the "Flows do WhatsApp" list: name, status, categories and
// number. Clicking opens the Flow; the eye opens the Meta preview and the menu
// has the same actions as the Flow view (publish, deprecate, delete a draft).
const props = defineProps({
  flow: {
    type: Object,
    required: true,
  },
  inbox: {
    type: Object,
    required: true,
  },
  isPreviewLoading: {
    type: Boolean,
    default: false,
  },
});

const emit = defineEmits(['open', 'edit', 'preview', 'action']);
const { t } = useI18n();
const isMenuOpen = ref(false);

const isDraft = computed(() => props.flow.status === 'DRAFT');
const errorsCount = computed(() => props.flow.validation_errors?.length || 0);

const categoryNames = computed(() =>
  (props.flow.categories || [])
    .map(category =>
      t(`WHATSAPP_FLOWS.CATEGORIES.${category}`, category.replace(/_/g, ' '))
    )
    .join(', ')
);

const numberText = computed(() => {
  const name = props.flow.inbox_name || props.inbox.name || '';
  const phone = props.inbox.phone_number;
  return phone ? `${name} · ${phone}` : name;
});

const menuItems = computed(() => {
  const items = [];
  if (isDraft.value) {
    items.push({
      label: t('WHATSAPP_FLOWS.PAGE.ROW.EDIT'),
      icon: 'i-lucide-pencil',
      action: 'edit',
      value: 'edit',
    });
  }
  items.push({
    label: t('WHATSAPP_FLOWS.PAGE.ROW.CONFIGURE'),
    icon: 'i-lucide-settings-2',
    action: 'open',
    value: 'open',
  });
  if (isDraft.value) {
    items.push({
      label: t('WHATSAPP_FLOWS.ACTIONS.PUBLISH'),
      icon: 'i-lucide-send',
      action: 'publish',
      value: 'publish',
      disabled: errorsCount.value > 0,
    });
  }
  if (DEPRECATABLE_STATUSES.includes(props.flow.status)) {
    items.push({
      label: t('WHATSAPP_FLOWS.ACTIONS.DEPRECATE'),
      icon: 'i-lucide-archive',
      action: 'deprecate',
      value: 'deprecate',
    });
  }
  if (isDraft.value) {
    items.push({
      label: t('WHATSAPP_FLOWS.ACTIONS.DELETE'),
      icon: 'i-lucide-trash-2',
      action: 'delete',
      value: 'delete',
    });
  }
  return items;
});

const closeMenu = () => {
  isMenuOpen.value = false;
};

const onMenuAction = ({ action }) => {
  closeMenu();
  if (action === 'open') emit('open');
  else if (action === 'edit') emit('edit');
  else emit('action', action);
};
</script>

<template>
  <div
    class="flex items-center justify-between gap-3 sm:gap-4 py-4 cursor-pointer group"
    role="button"
    tabindex="0"
    data-test-id="flows-row"
    @click="emit('open')"
    @keydown.self.enter="emit('open')"
    @keydown.self.space.prevent="emit('open')"
  >
    <div class="flex items-center min-w-0 gap-3">
      <span
        class="hidden sm:grid border rounded-xl shadow-sm size-10 shrink-0 place-items-center bg-n-alpha-3 border-n-strong ring ring-n-solid-1"
      >
        <ChannelIcon :inbox="inbox" class="size-5 text-n-slate-11" />
      </span>
      <div class="flex flex-col min-w-0 gap-1">
        <div class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1">
          <span class="min-w-0 break-words text-heading-3 text-n-slate-12">
            {{ flow.name }}
          </span>
          <WhatsappFlowStatusBadge :status="flow.status" class="shrink-0" />
        </div>
        <div
          class="flex flex-wrap items-center min-w-0 gap-x-2 gap-y-1 text-body-main text-n-slate-11"
        >
          <span v-if="categoryNames" data-test-id="flows-row-categories">
            {{ categoryNames }}
          </span>
          <div
            v-if="categoryNames && numberText"
            class="hidden w-px h-3 rounded-lg sm:block bg-n-strong"
          />
          <span
            class="min-w-0 max-w-full break-words"
            data-test-id="flows-row-number"
          >
            {{ numberText }}
          </span>
          <template v-if="errorsCount">
            <div class="hidden w-px h-3 rounded-lg sm:block bg-n-strong" />
            <span class="text-n-amber-11">
              {{
                t(
                  'WHATSAPP_FLOWS.SETTINGS.ERRORS_COUNT',
                  { count: errorsCount },
                  errorsCount
                )
              }}
            </span>
          </template>
        </div>
      </div>
    </div>
    <div class="flex items-center gap-2 shrink-0" @click.stop @keydown.stop>
      <Button
        v-tooltip.top="t('WHATSAPP_FLOWS.PAGE.ROW.PREVIEW')"
        icon="i-lucide-eye"
        color="slate"
        size="sm"
        :is-loading="isPreviewLoading"
        :aria-label="
          t('WHATSAPP_FLOWS.PAGE.ROW.PREVIEW_OPEN', { name: flow.name })
        "
        data-test-id="flows-row-preview"
        @click="emit('preview')"
      />
      <div v-on-click-outside="closeMenu" class="relative">
        <Button
          icon="i-lucide-ellipsis-vertical"
          color="slate"
          size="sm"
          variant="ghost"
          :aria-label="t('WHATSAPP_FLOWS.PAGE.ROW.MORE', { name: flow.name })"
          :aria-expanded="isMenuOpen"
          data-test-id="flows-row-more"
          @click="isMenuOpen = !isMenuOpen"
        />
        <DropdownMenu
          v-if="isMenuOpen"
          :menu-items="menuItems"
          class="mt-1 top-full min-w-44 ltr:right-0 rtl:left-0"
          data-test-id="flows-row-menu"
          @action="onMenuAction"
        />
      </div>
    </div>
  </div>
</template>
