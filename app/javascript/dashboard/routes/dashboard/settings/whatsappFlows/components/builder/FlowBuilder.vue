<script setup>
import { computed, nextTick, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import Draggable from 'vuedraggable';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import FlowBlockEditor from './FlowBlockEditor.vue';
import FlowPhonePreview from './FlowPhonePreview.vue';
import CharCount from './CharCount.vue';
import {
  BLOCK_TYPES,
  PAGE_LIMITS,
  isFieldBlock,
  maxLength,
  newBlock,
  newScreen,
} from './blocks';
import { validateFlowModel } from './validator';

// Visual Flow editor: pages, blocks of each page and a live phone preview.
// It owns a copy of the model and reports every change (`change`); the parent
// turns it into Flow JSON only when saving.
const props = defineProps({
  initialModel: { type: Object, required: true },
  showErrors: { type: Boolean, default: false },
  // Custom attributes of contacts, offered as "save the answer to".
  contactAttributes: { type: Array, default: () => [] },
});

const emit = defineEmits(['change']);

const FOOTER_MAX = maxLength(null, 'footer');

const { t } = useI18n();
const copy = value => JSON.parse(JSON.stringify(value));
const model = ref(copy(props.initialModel));
const selectedKey = ref(model.value.screens[0]?.key || '');
const mobileTab = ref('edit');

// A new starting point (e.g. a ready template) replaces the whole model.
watch(
  () => props.initialModel,
  value => {
    model.value = copy(value);
    selectedKey.value = model.value.screens[0]?.key || '';
  }
);

watch(model, value => emit('change', value), { deep: true, immediate: true });

const screens = computed(() => model.value.screens);
const selectedIndex = computed(() =>
  Math.max(
    0,
    screens.value.findIndex(screen => screen.key === selectedKey.value)
  )
);
const selected = computed(() => screens.value[selectedIndex.value]);
const isLastSelected = computed(
  () => selectedIndex.value === screens.value.length - 1
);
const nextTitle = computed(
  () => screens.value[selectedIndex.value + 1]?.title || ''
);

const issues = computed(() => validateFlowModel(model.value));
const visibleIssues = computed(() => (props.showErrors ? issues.value : []));
const pageHasIssues = key =>
  visibleIssues.value.some(issue => issue.screenKey === key);
const pageIssue = target =>
  visibleIssues.value.find(
    issue =>
      issue.screenKey === selected.value?.key &&
      !issue.blockKey &&
      issue.target === target
  ) || null;
const blockIssues = key =>
  visibleIssues.value.filter(issue => issue.blockKey === key);
const pageBlocksIssues = computed(() =>
  visibleIssues.value.filter(
    issue =>
      issue.screenKey === selected.value?.key &&
      !issue.blockKey &&
      issue.target === 'blocks'
  )
);
const issueMessage = issue =>
  t(`WHATSAPP_FLOWS.BUILDER.ERRORS.${issue.code}`, { ...issue.params });
const footerError = computed(() => {
  const issue = pageIssue('footer');
  if (issue) return issueMessage(issue);
  return (selected.value?.footerLabel || '').length > FOOTER_MAX
    ? t('WHATSAPP_FLOWS.BUILDER.ERRORS.MAX_CHARS', { max: FOOTER_MAX })
    : '';
});

const inputClass =
  '!mb-0 w-full rounded-lg border-0 bg-n-surface-1 px-3 py-2 text-sm text-n-slate-12 outline outline-1 -outline-offset-1 focus:outline-n-blue-9';

const pageLabel = (screen, index) =>
  screen.title?.trim() ||
  t('WHATSAPP_FLOWS.BUILDER.PAGES.UNTITLED', { number: index + 1 });

const move = (list, from, to) => {
  if (to < 0 || to >= list.length) return;
  const [item] = list.splice(from, 1);
  list.splice(to, 0, item);
};

// Pages ---------------------------------------------------------------------
const addPage = () => {
  const previous = screens.value[screens.value.length - 1];
  if (
    previous &&
    previous.footerLabel === t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT')
  ) {
    previous.footerLabel = t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_NEXT');
  }
  const screen = newScreen({
    title: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.PAGE_TITLE', {
      number: screens.value.length + 1,
    }),
    footerLabel: t('WHATSAPP_FLOWS.BUILDER.DEFAULTS.FOOTER_SUBMIT'),
  });
  screens.value.push(screen);
  selectedKey.value = screen.key;
};

const removePage = index => {
  if (screens.value.length <= 1) return;
  const [removed] = screens.value.splice(index, 1);
  if (removed.key === selectedKey.value) {
    selectedKey.value = screens.value[Math.max(0, index - 1)].key;
  }
};

// Blocks --------------------------------------------------------------------
const countOf = type =>
  (selected.value?.blocks || []).filter(block => block.type === type).length;
const isPageFull = computed(
  () => (selected.value?.blocks || []).length >= PAGE_LIMITS.blocks
);
const canAdd = type => {
  if (isPageFull.value) return false;
  if (type === 'image') return countOf('image') < PAGE_LIMITS.images;
  if (type === 'optIn') return countOf('optIn') < PAGE_LIMITS.optIns;
  return true;
};

const addBlock = type => {
  if (!selected.value || !canAdd(type)) return;
  const block = newBlock(type);
  selected.value.blocks.push(block);
  nextTick(() => {
    document
      .getElementById(`flow-block-${block.key}`)
      ?.querySelector('input, textarea, button[data-target]')
      ?.focus();
  });
};

const updateBlock = (block, patch) => Object.assign(block, patch);

const removeBlock = index => selected.value.blocks.splice(index, 1);

const blockName = block =>
  (isFieldBlock(block) && block.label?.trim()) ||
  t(`WHATSAPP_FLOWS.BUILDER.BLOCKS.${block.type}`);

// Problems ------------------------------------------------------------------
const issueSummary = issue => {
  const index = screens.value.findIndex(s => s.key === issue.screenKey);
  const screen = screens.value[index];
  const block = screen?.blocks.find(item => item.key === issue.blockKey);
  const message = issueMessage(issue);
  if (!screen) return message;
  const where = block
    ? `${pageLabel(screen, index)} · ${blockName(block)}`
    : pageLabel(screen, index);
  return `${where}: ${message}`;
};

const focusIssue = async issue => {
  if (!issue) return;
  if (issue.screenKey) selectedKey.value = issue.screenKey;
  mobileTab.value = 'edit';
  await nextTick();
  const container = issue.blockKey
    ? document.getElementById(`flow-block-${issue.blockKey}`)
    : document.getElementById('flow-page-editor');
  const target =
    container?.querySelector(`[data-target="${issue.target}"]`) || container;
  target?.scrollIntoView?.({ block: 'center', behavior: 'smooth' });
  target?.focus?.();
};

defineExpose({
  issues,
  focusFirstIssue: () => focusIssue(issues.value[0]),
});
</script>

<template>
  <div class="flex flex-col gap-4" data-test-id="flow-builder">
    <div
      class="grid grid-cols-2 gap-1 rounded-lg bg-n-alpha-2 p-1 lg:hidden"
      role="tablist"
    >
      <button
        v-for="tab in ['edit', 'preview']"
        :key="tab"
        type="button"
        role="tab"
        :aria-selected="mobileTab === tab"
        class="rounded-md px-3 py-1.5 text-sm font-medium"
        :class="
          mobileTab === tab
            ? 'bg-n-solid-1 text-n-slate-12 shadow-sm'
            : 'text-n-slate-11'
        "
        :data-test-id="`flow-builder-tab-${tab}`"
        @click="mobileTab = tab"
      >
        {{
          tab === 'edit'
            ? t('WHATSAPP_FLOWS.BUILDER.TABS.EDIT')
            : t('WHATSAPP_FLOWS.BUILDER.TABS.PREVIEW')
        }}
      </button>
    </div>

    <div class="grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_300px]">
      <div
        class="min-w-0 flex-col gap-5"
        :class="mobileTab === 'edit' ? 'flex' : 'hidden lg:flex'"
      >
        <div
          v-if="visibleIssues.length"
          class="flex flex-col gap-1 rounded-xl bg-n-ruby-3 p-3"
          data-test-id="flow-builder-issues"
        >
          <p class="text-sm font-medium text-n-ruby-11">
            {{
              t(
                'WHATSAPP_FLOWS.BUILDER.ISSUES_TITLE',
                { count: visibleIssues.length },
                visibleIssues.length
              )
            }}
          </p>
          <button
            v-for="(issue, index) in visibleIssues.slice(0, 8)"
            :key="index"
            type="button"
            class="break-words text-start text-sm text-n-ruby-11 underline-offset-2 hover:underline"
            data-test-id="flow-builder-issue"
            @click="focusIssue(issue)"
          >
            {{ issueSummary(issue) }}
          </button>
        </div>

        <section class="flex flex-col gap-2">
          <div class="flex items-center justify-between gap-2">
            <h4 class="text-sm font-medium text-n-slate-12">
              {{ t('WHATSAPP_FLOWS.BUILDER.PAGES.TITLE') }}
            </h4>
            <NextButton
              faded
              sm
              icon="i-lucide-plus"
              :label="t('WHATSAPP_FLOWS.BUILDER.PAGES.ADD')"
              data-test-id="flow-builder-add-page"
              @click="addPage"
            />
          </div>
          <Draggable
            v-model="model.screens"
            item-key="key"
            handle=".page-handle"
            ghost-class="opacity-40"
            :animation="150"
            class="flex flex-col gap-1"
          >
            <template #item="{ element, index }">
              <div
                class="flex items-center gap-1 rounded-lg border px-1 py-1"
                :class="[
                  element.key === selected?.key
                    ? 'border-n-blue-8 bg-n-blue-2'
                    : 'border-n-weak',
                  pageHasIssues(element.key) ? '!border-n-ruby-8' : '',
                ]"
                data-test-id="flow-builder-page"
              >
                <button
                  type="button"
                  class="page-handle flex size-7 flex-shrink-0 cursor-grab items-center justify-center rounded-md text-n-slate-10 hover:bg-n-alpha-2"
                  :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.DRAG')"
                  :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.DRAG')"
                >
                  <Icon
                    icon="i-lucide-grip-vertical"
                    class="size-4 flex-shrink-0"
                  />
                </button>
                <button
                  type="button"
                  class="min-w-0 flex-1 break-words px-1 py-1 text-start text-sm text-n-slate-12"
                  :aria-current="element.key === selected?.key"
                  data-test-id="flow-builder-page-select"
                  @click="selectedKey = element.key"
                >
                  <span class="text-n-slate-10">{{ index + 1 }}.</span>
                  {{ pageLabel(element, index) }}
                </button>
                <NextButton
                  ghost
                  slate
                  xs
                  icon="i-lucide-arrow-up"
                  :disabled="index === 0"
                  :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_UP')"
                  :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_UP')"
                  @click="move(model.screens, index, index - 1)"
                />
                <NextButton
                  ghost
                  slate
                  xs
                  icon="i-lucide-arrow-down"
                  :disabled="index === model.screens.length - 1"
                  :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_DOWN')"
                  :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_DOWN')"
                  @click="move(model.screens, index, index + 1)"
                />
                <NextButton
                  ghost
                  ruby
                  xs
                  icon="i-lucide-trash-2"
                  :disabled="model.screens.length <= 1"
                  :aria-label="t('WHATSAPP_FLOWS.BUILDER.PAGES.REMOVE')"
                  :title="t('WHATSAPP_FLOWS.BUILDER.PAGES.REMOVE')"
                  data-test-id="flow-builder-page-remove"
                  @click="removePage(index)"
                />
              </div>
            </template>
          </Draggable>
        </section>

        <section
          v-if="selected"
          id="flow-page-editor"
          class="flex flex-col gap-4 rounded-xl border border-n-weak p-3 sm:p-4"
          data-test-id="flow-builder-page-editor"
        >
          <label class="flex flex-col gap-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('WHATSAPP_FLOWS.BUILDER.PAGES.PAGE_TITLE') }}
            </span>
            <input
              v-model="selected.title"
              type="text"
              data-target="title"
              :placeholder="t('WHATSAPP_FLOWS.BUILDER.PAGES.PAGE_TITLE_HINT')"
              :class="[
                inputClass,
                pageIssue('title') ? 'outline-n-ruby-9' : 'outline-n-weak',
              ]"
              data-test-id="flow-builder-page-title"
            />
            <span v-if="pageIssue('title')" class="text-xs text-n-ruby-11">
              {{ issueMessage(pageIssue('title')) }}
            </span>
          </label>

          <div class="flex flex-col gap-2">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('WHATSAPP_FLOWS.BUILDER.BLOCKS_TITLE') }}
            </span>
            <p
              v-if="!selected.blocks.length"
              class="rounded-lg border border-dashed border-n-weak p-3 text-center text-sm text-n-slate-11"
            >
              {{ t('WHATSAPP_FLOWS.BUILDER.NO_BLOCKS') }}
            </p>
            <Draggable
              v-model="selected.blocks"
              item-key="key"
              handle=".drag-handle"
              ghost-class="opacity-40"
              :animation="150"
              class="flex flex-col gap-2"
            >
              <template #item="{ element, index }">
                <FlowBlockEditor
                  :block="element"
                  :index="index"
                  :total="selected.blocks.length"
                  :issues="blockIssues(element.key)"
                  :contact-attributes="contactAttributes"
                  @update="patch => updateBlock(element, patch)"
                  @move="delta => move(selected.blocks, index, index + delta)"
                  @remove="removeBlock(index)"
                />
              </template>
            </Draggable>
          </div>

          <div class="flex flex-col gap-2" data-target="blocks" tabindex="-1">
            <span class="text-sm font-medium text-n-slate-12">
              {{ t('WHATSAPP_FLOWS.BUILDER.ADD_BLOCK') }}
            </span>
            <span
              v-for="(issue, index) in pageBlocksIssues"
              :key="index"
              class="text-xs text-n-ruby-11"
            >
              {{ issueMessage(issue) }}
            </span>
            <div class="grid grid-cols-2 gap-2 sm:grid-cols-3">
              <button
                v-for="item in BLOCK_TYPES"
                :key="item.type"
                type="button"
                class="flex min-w-0 items-center gap-2 rounded-lg border border-n-weak px-2 py-2 text-start text-xs text-n-slate-12 hover:bg-n-alpha-2 disabled:cursor-not-allowed disabled:opacity-50"
                :disabled="!canAdd(item.type)"
                :data-test-id="`flow-builder-add-${item.type}`"
                @click="addBlock(item.type)"
              >
                <Icon
                  :icon="item.icon"
                  class="size-4 flex-shrink-0 text-n-slate-11"
                />
                <span class="min-w-0 break-words leading-tight">
                  {{ t(`WHATSAPP_FLOWS.BUILDER.BLOCKS.${item.type}`) }}
                </span>
              </button>
            </div>
            <span class="text-xs text-n-slate-11">
              {{
                isPageFull
                  ? t('WHATSAPP_FLOWS.BUILDER.PAGE_FULL', {
                      max: PAGE_LIMITS.blocks,
                    })
                  : t('WHATSAPP_FLOWS.BUILDER.LIMITS_HINT', {
                      images: PAGE_LIMITS.images,
                      optIns: PAGE_LIMITS.optIns,
                    })
              }}
            </span>
          </div>

          <label class="flex flex-col gap-1">
            <span class="flex items-center justify-between gap-2">
              <span class="text-sm font-medium text-n-slate-12">
                {{ t('WHATSAPP_FLOWS.BUILDER.PAGES.FOOTER') }}
              </span>
              <CharCount :value="selected.footerLabel" :max="FOOTER_MAX" />
            </span>
            <input
              v-model="selected.footerLabel"
              type="text"
              data-target="footer"
              :class="[
                inputClass,
                footerError ? 'outline-n-ruby-9' : 'outline-n-weak',
              ]"
              data-test-id="flow-builder-footer"
            />
            <span v-if="footerError" class="text-xs text-n-ruby-11">
              {{ footerError }}
            </span>
            <span
              class="text-xs text-n-slate-11"
              data-test-id="flow-builder-footer-hint"
            >
              {{
                isLastSelected
                  ? t('WHATSAPP_FLOWS.BUILDER.PAGES.FOOTER_LAST')
                  : t('WHATSAPP_FLOWS.BUILDER.PAGES.FOOTER_NEXT', {
                      page:
                        nextTitle ||
                        t('WHATSAPP_FLOWS.BUILDER.PAGES.UNTITLED', {
                          number: selectedIndex + 2,
                        }),
                    })
              }}
            </span>
          </label>
        </section>
      </div>

      <div :class="mobileTab === 'preview' ? 'block' : 'hidden lg:block'">
        <div class="flex flex-col gap-2 lg:sticky lg:top-4">
          <FlowPhonePreview
            :model="model"
            :active-key="selected?.key || ''"
            @select="key => (selectedKey = key)"
          />
          <p class="text-center text-xs text-n-slate-11">
            {{ t('WHATSAPP_FLOWS.BUILDER.PREVIEW.HINT') }}
          </p>
        </div>
      </div>
    </div>
  </div>
</template>
