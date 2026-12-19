<script setup>
import { computed, nextTick, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useMapGetter } from 'dashboard/composables/store';
import { isContactLabel } from 'dashboard/helper/labelUsage';

import Button from 'dashboard/components-next/button/Button.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Popover from 'dashboard/components-next/popover/Popover.vue';

// Picks the labels to add to (or remove from) the marked rows.
const props = defineProps({
  label: { type: String, required: true },
  icon: { type: String, required: true },
  disabled: { type: Boolean, default: false },
  // true: offer only the labels used on contacts (for adding to contacts).
  contactLabelsOnly: { type: Boolean, default: false },
});

const emit = defineEmits(['apply']);

const { t } = useI18n();
const labels = useMapGetter('labels/getLabels');

const buttonRef = ref(null);
const searchRef = ref(null);
const search = ref('');
const picked = ref([]);

const matches = computed(() => {
  const term = search.value.trim().toLowerCase();
  return labels.value.filter(
    label =>
      (!props.contactLabelsOnly || isContactLabel(label)) &&
      label.title.toLowerCase().includes(term)
  );
});

const onShow = async () => {
  search.value = '';
  picked.value = [];
  await nextTick();
  searchRef.value?.focus();
};

// Otherwise the focus would go to the top of the page with the closed form.
const close = hide => {
  hide();
  buttonRef.value?.$el?.focus();
};

const toggle = (title, checked) => {
  picked.value = checked
    ? [...picked.value, title]
    : picked.value.filter(item => item !== title);
};

const apply = hide => {
  const chosen = picked.value;
  close(hide);
  emit('apply', chosen);
};
</script>

<template>
  <Popover disable-mobile-view align="start" @show="onShow">
    <template #default="{ isOpen }">
      <Button
        ref="buttonRef"
        :label="props.label"
        :icon="icon"
        variant="ghost"
        color="slate"
        size="sm"
        type="button"
        aria-haspopup="dialog"
        :aria-expanded="isOpen"
        :disabled="disabled"
      />
    </template>
    <template #content="{ hide }">
      <form
        role="dialog"
        :aria-label="props.label"
        class="flex flex-col w-64 gap-2 p-3"
        @submit.prevent="picked.length && apply(hide)"
        @keydown.esc.stop="close(hide)"
      >
        <input
          ref="searchRef"
          v-model="search"
          type="search"
          :placeholder="t('LISTING.BULK.SEARCH_LABELS')"
          :aria-label="t('LISTING.BULK.SEARCH_LABELS')"
          class="reset-base w-full h-8 px-2 text-sm rounded-lg outline outline-1 outline-n-weak focus:outline-n-brand bg-n-alpha-black2 text-n-slate-12 placeholder:text-n-slate-10"
        />
        <div class="flex flex-col overflow-y-auto max-h-56">
          <label
            v-for="item in matches"
            :key="item.id"
            class="flex items-center gap-2 px-1 py-1.5 text-sm rounded-lg cursor-pointer hover:bg-n-alpha-2 text-n-slate-12"
          >
            <Checkbox
              :model-value="picked.includes(item.title)"
              class="shrink-0"
              @change="toggle(item.title, $event.target.checked)"
            />
            <span
              class="rounded-sm size-2 shrink-0"
              :style="{ background: item.color }"
            />
            <span class="min-w-0 break-words">{{ item.title }}</span>
          </label>
          <p
            v-if="!matches.length"
            class="px-1 py-2 mb-0 text-sm text-n-slate-11"
          >
            {{ t('LISTING.BULK.NO_LABELS') }}
          </p>
        </div>
        <Button
          type="submit"
          size="sm"
          :label="t('LISTING.BULK.APPLY')"
          :disabled="!picked.length"
        />
      </form>
    </template>
  </Popover>
</template>
