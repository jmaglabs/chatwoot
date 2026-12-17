<script setup>
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import Draggable from 'vuedraggable';
import NextButton from 'dashboard/components-next/button/Button.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import Icon from 'dashboard/components-next/icon/Icon.vue';
import CharCount from './CharCount.vue';
import {
  CHOICE_TYPES,
  PAGE_LIMITS,
  blockInfo,
  hasHelper,
  maxLength,
  newOption,
} from './blocks';
import {
  CUSTOM_ATTRIBUTE_PREFIX,
  UNIQUE_TARGETS,
  contactFieldsFor,
} from './mapping';

// One block of a page. It never changes the block itself: every edit goes up
// as a patch (`update`), applied by the editor that owns the model.
const props = defineProps({
  block: { type: Object, required: true },
  index: { type: Number, required: true },
  total: { type: Number, required: true },
  issues: { type: Array, default: () => [] },
  contactAttributes: { type: Array, default: () => [] },
});

const emit = defineEmits(['update', 'move', 'remove']);

const MAX_IMAGE_BYTES = 300 * 1024;
const IMAGE_TYPES = ['image/jpeg', 'image/png'];

const { t } = useI18n();
const fileInput = ref(null);
const imageError = ref('');

const info = computed(() => blockInfo(props.block.type));
const typeLabel = computed(() =>
  t(`WHATSAPP_FLOWS.BUILDER.BLOCKS.${props.block.type}`)
);
const isText = computed(() => ['heading', 'text'].includes(props.block.type));
const isChoice = computed(() => CHOICE_TYPES.includes(props.block.type));
const isField = computed(() => Boolean(info.value?.field));
const isOptIn = computed(() => props.block.type === 'optIn');

const inputClass =
  '!mb-0 w-full rounded-lg border-0 bg-n-surface-1 px-3 py-2 text-sm text-n-slate-12 outline outline-1 -outline-offset-1 outline-n-weak focus:outline-n-blue-9';

const issueFor = target =>
  props.issues.find(issue => issue.target === target) || null;
const issueText = issue =>
  issue ? t(`WHATSAPP_FLOWS.BUILDER.ERRORS.${issue.code}`, issue.params) : '';
const limit = target => maxLength(props.block, target);
const isTooLong = (value, target) =>
  Boolean(limit(target)) && String(value ?? '').length > limit(target);
// Saved problem of the input, or (while typing) a text over Meta's limit.
const fieldError = (target, value, limitTarget = target) => {
  const issue = issueFor(target);
  if (issue) return issueText(issue);
  return isTooLong(value, limitTarget)
    ? t('WHATSAPP_FLOWS.BUILDER.ERRORS.MAX_CHARS', { max: limit(limitTarget) })
    : '';
};
const invalidClass = (target, value, limitTarget = target) =>
  issueFor(target) || isTooLong(value, limitTarget)
    ? '!outline-n-ruby-9'
    : 'outline-n-weak';

const update = patch => emit('update', patch);

// Where the answer is saved on the contact. A saved choice the list no longer
// has (e.g. a removed attribute) stays visible so it is not lost silently.
const contactFields = computed(() => {
  const fields = contactFieldsFor(props.block.type);
  const current = props.block.saveTo;
  if (UNIQUE_TARGETS.includes(current)) {
    if (!fields.includes(current)) fields.push(current);
  }
  return fields;
});
const attributeTargets = computed(() => {
  const targets = props.contactAttributes.map(attribute => ({
    value: `${CUSTOM_ATTRIBUTE_PREFIX}${attribute.attribute_key}`,
    label: attribute.attribute_display_name || attribute.attribute_key,
  }));
  const current = props.block.saveTo || '';
  if (
    current.startsWith(CUSTOM_ATTRIBUTE_PREFIX) &&
    !targets.some(target => target.value === current)
  ) {
    targets.push({
      value: current,
      label: current.slice(CUSTOM_ATTRIBUTE_PREFIX.length),
    });
  }
  return targets;
});

const imageSrc = computed(() => {
  if (!props.block.src) return '';
  const type = props.block.src.startsWith('iVBOR') ? 'png' : 'jpeg';
  return `data:image/${type};base64,${props.block.src}`;
});

const readImage = event => {
  const [file] = event.target.files || [];
  event.target.value = '';
  if (!file) return;
  if (!IMAGE_TYPES.includes(file.type)) {
    imageError.value = t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_TYPE');
    return;
  }
  if (file.size > MAX_IMAGE_BYTES) {
    imageError.value = t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_TOO_LARGE');
    return;
  }
  imageError.value = '';
  const reader = new FileReader();
  reader.onload = () => {
    const result = String(reader.result || '');
    update({ src: result.slice(result.indexOf(',') + 1) });
  };
  reader.readAsDataURL(file);
};

const options = computed({
  get: () => props.block.options || [],
  set: value => update({ options: value }),
});

const setOptionTitle = (key, title) => {
  options.value = options.value.map(option =>
    option.key === key ? { ...option, title } : option
  );
};
const addOption = () => {
  options.value = [...options.value, newOption('')];
};
const removeOption = key => {
  options.value = options.value.filter(option => option.key !== key);
};
</script>

<template>
  <div
    :id="`flow-block-${block.key}`"
    class="flex flex-col gap-3 rounded-xl border bg-n-solid-1 p-3"
    :class="issues.length ? 'border-n-ruby-7' : 'border-n-weak'"
    data-test-id="flow-builder-block"
  >
    <div class="flex items-center gap-2 min-w-0">
      <button
        type="button"
        class="drag-handle flex size-7 flex-shrink-0 cursor-grab items-center justify-center rounded-md text-n-slate-10 hover:bg-n-alpha-2 active:cursor-grabbing"
        :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.DRAG')"
        :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.DRAG')"
      >
        <Icon icon="i-lucide-grip-vertical" class="size-4 flex-shrink-0" />
      </button>
      <Icon :icon="info?.icon" class="size-4 flex-shrink-0 text-n-slate-11" />
      <span
        class="min-w-0 flex-1 break-words text-sm font-medium leading-tight text-n-slate-12"
        data-test-id="flow-builder-block-type"
      >
        {{ typeLabel }}
      </span>
      <NextButton
        ghost
        slate
        xs
        icon="i-lucide-arrow-up"
        :disabled="index === 0"
        :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_UP')"
        :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_UP')"
        @click="emit('move', -1)"
      />
      <NextButton
        ghost
        slate
        xs
        icon="i-lucide-arrow-down"
        :disabled="index === total - 1"
        :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_DOWN')"
        :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.MOVE_DOWN')"
        @click="emit('move', 1)"
      />
      <NextButton
        ghost
        ruby
        xs
        icon="i-lucide-trash-2"
        :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.REMOVE_BLOCK')"
        :title="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.REMOVE_BLOCK')"
        data-test-id="flow-builder-block-remove"
        @click="emit('remove')"
      />
    </div>

    <label v-if="isText" class="flex flex-col gap-1">
      <span class="flex items-center justify-between gap-2">
        <span class="text-xs font-medium text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.TEXT') }}
        </span>
        <CharCount
          :value="block.text"
          :max="limit('text')"
          :show-from="block.type === 'heading' ? 0 : 3500"
        />
      </span>
      <input
        v-if="block.type === 'heading'"
        :value="block.text"
        type="text"
        data-target="text"
        :placeholder="t('WHATSAPP_FLOWS.BUILDER.FIELDS.HEADING_PLACEHOLDER')"
        :class="[inputClass, invalidClass('text', block.text)]"
        @input="update({ text: $event.target.value })"
      />
      <textarea
        v-else
        :value="block.text"
        rows="3"
        data-target="text"
        :placeholder="t('WHATSAPP_FLOWS.BUILDER.FIELDS.TEXT_PLACEHOLDER')"
        :class="[inputClass, invalidClass('text', block.text)]"
        @input="update({ text: $event.target.value })"
      />
      <span
        v-if="fieldError('text', block.text)"
        class="text-xs text-n-ruby-11"
      >
        {{ fieldError('text', block.text) }}
      </span>
    </label>

    <div v-if="block.type === 'image'" class="flex flex-col gap-2">
      <div class="flex flex-wrap items-center gap-3">
        <img
          v-if="imageSrc"
          :src="imageSrc"
          alt=""
          class="h-16 w-auto max-w-full rounded-lg object-contain bg-n-alpha-2"
        />
        <NextButton
          faded
          slate
          sm
          icon="i-lucide-upload"
          data-target="src"
          :label="
            block.src
              ? t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_CHANGE')
              : t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_PICK')
          "
          @click="fileInput?.click()"
        />
        <input
          ref="fileInput"
          type="file"
          accept="image/jpeg,image/png"
          class="hidden"
          data-test-id="flow-builder-image-file"
          @change="readImage"
        />
      </div>
      <p class="text-xs text-n-slate-11">
        {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_HINT') }}
      </p>
      <p
        v-if="imageError || issueFor('src')"
        class="text-xs text-n-ruby-11"
        data-test-id="flow-builder-image-error"
      >
        {{ imageError || issueText(issueFor('src')) }}
      </p>
      <label class="flex flex-col gap-1">
        <span class="text-xs font-medium text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.IMAGE_ALT') }}
        </span>
        <input
          :value="block.altText"
          type="text"
          class="outline-n-weak"
          :class="[inputClass]"
          @input="update({ altText: $event.target.value })"
        />
      </label>
    </div>

    <template v-if="isField">
      <label class="flex flex-col gap-1">
        <span class="flex items-center justify-between gap-2">
          <span class="text-xs font-medium text-n-slate-11">
            {{
              isOptIn
                ? t('WHATSAPP_FLOWS.BUILDER.FIELDS.OPTIN_LABEL')
                : t('WHATSAPP_FLOWS.BUILDER.FIELDS.LABEL')
            }}
          </span>
          <CharCount :value="block.label" :max="limit('label')" />
        </span>
        <input
          :value="block.label"
          type="text"
          data-target="label"
          :placeholder="
            isOptIn
              ? t('WHATSAPP_FLOWS.BUILDER.FIELDS.OPTIN_PLACEHOLDER')
              : t('WHATSAPP_FLOWS.BUILDER.FIELDS.LABEL_PLACEHOLDER')
          "
          :class="[inputClass, invalidClass('label', block.label)]"
          data-test-id="flow-builder-label"
          @input="update({ label: $event.target.value })"
        />
        <span
          v-if="fieldError('label', block.label)"
          class="text-xs text-n-ruby-11"
        >
          {{ fieldError('label', block.label) }}
          <template v-if="hasHelper(block) && isTooLong(block.label, 'label')">
            {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.LABEL_TIP') }}
          </template>
        </span>
      </label>

      <label v-if="hasHelper(block)" class="flex flex-col gap-1">
        <span class="flex items-center justify-between gap-2">
          <span class="text-xs font-medium text-n-slate-11">
            {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.HELPER') }}
          </span>
          <CharCount
            :value="block.helper"
            :max="limit('helper')"
            :show-from="1"
          />
        </span>
        <input
          :value="block.helper"
          type="text"
          data-target="helper"
          :placeholder="t('WHATSAPP_FLOWS.BUILDER.FIELDS.HELPER_PLACEHOLDER')"
          :class="[inputClass, invalidClass('helper', block.helper)]"
          data-test-id="flow-builder-helper"
          @input="update({ helper: $event.target.value })"
        />
        <span
          v-if="fieldError('helper', block.helper)"
          class="text-xs text-n-ruby-11"
        >
          {{ fieldError('helper', block.helper) }}
        </span>
      </label>

      <div v-if="isChoice" class="flex flex-col gap-2">
        <span class="text-xs font-medium text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.OPTIONS') }}
        </span>
        <Draggable
          v-model="options"
          item-key="key"
          handle=".option-handle"
          ghost-class="opacity-40"
          :animation="150"
          class="flex flex-col gap-2"
        >
          <template #item="{ element, index: optionIndex }">
            <div class="flex flex-col gap-1">
              <div class="flex items-center gap-1">
                <button
                  type="button"
                  class="option-handle flex size-7 flex-shrink-0 cursor-grab items-center justify-center rounded-md text-n-slate-10 hover:bg-n-alpha-2"
                  :aria-label="t('WHATSAPP_FLOWS.BUILDER.ACTIONS.DRAG')"
                >
                  <Icon
                    icon="i-lucide-grip-vertical"
                    class="size-4 flex-shrink-0"
                  />
                </button>
                <input
                  :value="element.title"
                  type="text"
                  :data-target="`option-${element.key}`"
                  :placeholder="
                    t('WHATSAPP_FLOWS.BUILDER.FIELDS.OPTION_PLACEHOLDER', {
                      number: optionIndex + 1,
                    })
                  "
                  class="min-w-0 flex-1"
                  :class="[
                    inputClass,
                    invalidClass(
                      `option-${element.key}`,
                      element.title,
                      'option'
                    ),
                  ]"
                  data-test-id="flow-builder-option"
                  @input="setOptionTitle(element.key, $event.target.value)"
                />
                <NextButton
                  ghost
                  slate
                  xs
                  icon="i-lucide-x"
                  :aria-label="
                    t('WHATSAPP_FLOWS.BUILDER.FIELDS.REMOVE_OPTION', {
                      number: optionIndex + 1,
                    })
                  "
                  @click="removeOption(element.key)"
                />
              </div>
              <span
                v-if="
                  fieldError(`option-${element.key}`, element.title, 'option')
                "
                class="flex items-center justify-between gap-2 ps-8 text-xs text-n-ruby-11"
              >
                <span class="min-w-0 break-words">
                  {{
                    fieldError(`option-${element.key}`, element.title, 'option')
                  }}
                </span>
                <CharCount :value="element.title" :max="limit('option')" />
              </span>
              <span
                v-else-if="(element.title || '').length >= limit('option') - 5"
                class="flex justify-end"
              >
                <CharCount :value="element.title" :max="limit('option')" />
              </span>
            </div>
          </template>
        </Draggable>
        <span v-if="issueFor('options')" class="text-xs text-n-ruby-11">
          {{ issueText(issueFor('options')) }}
        </span>
        <div v-if="options.length < PAGE_LIMITS.options">
          <NextButton
            link
            sm
            icon="i-lucide-plus"
            :label="t('WHATSAPP_FLOWS.BUILDER.FIELDS.ADD_OPTION')"
            data-test-id="flow-builder-add-option"
            @click="addOption"
          />
        </div>
      </div>

      <label class="flex items-center gap-2 text-sm text-n-slate-12">
        <Switch
          :model-value="block.required"
          data-test-id="flow-builder-required"
          @update:model-value="value => update({ required: value })"
        />
        {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.REQUIRED') }}
      </label>

      <label class="flex flex-col gap-1">
        <span class="text-xs font-medium text-n-slate-11">
          {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO') }}
        </span>
        <select
          :value="block.saveTo || ''"
          data-target="saveTo"
          data-test-id="flow-builder-save-to"
          :class="[inputClass, invalidClass('saveTo', '')]"
          @change="update({ saveTo: $event.target.value })"
        >
          <option value="">
            {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO_NONE') }}
          </option>
          <optgroup
            v-if="contactFields.length"
            :label="t('WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO_CONTACT')"
          >
            <option
              v-for="target in contactFields"
              :key="target"
              :value="target"
            >
              {{
                t(
                  `WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO_${target.toUpperCase()}`
                )
              }}
            </option>
          </optgroup>
          <optgroup
            v-if="attributeTargets.length"
            :label="t('WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO_ATTRIBUTES')"
          >
            <option
              v-for="target in attributeTargets"
              :key="target.value"
              :value="target.value"
            >
              {{ target.label }}
            </option>
          </optgroup>
        </select>
        <span
          v-if="issueFor('saveTo')"
          class="text-xs text-n-ruby-11"
          data-test-id="flow-builder-save-to-error"
        >
          {{ issueText(issueFor('saveTo')) }}
        </span>
        <span
          v-else-if="block.saveTo === 'phone'"
          class="text-xs text-n-slate-11"
        >
          {{ t('WHATSAPP_FLOWS.BUILDER.FIELDS.SAVE_TO_PHONE_HINT') }}
        </span>
      </label>
    </template>
  </div>
</template>
