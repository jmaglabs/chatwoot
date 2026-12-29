<script setup>
// Where each person arranges their own side menu: order of the groups and of
// the screens in them, and what stays hidden. Nothing changes until "Save".
import { computed, ref } from 'vue';
import Draggable from 'vuedraggable';
import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import SidebarOrganizerRow from './SidebarOrganizerRow.vue';

const props = defineProps({
  // [{ name, label, isShown, items: [{ name, label, icon, isShown }] }]
  sections: { type: Array, required: true },
  // The same list in the order of the product, with everything shown.
  defaultSections: { type: Array, required: true },
  // The saved layout may be of screens this account does not have.
  hasSavedLayout: { type: Boolean, default: false },
});

const emit = defineEmits(['save']);

const dialog = ref(null);
const scroller = ref(null);
const draft = ref([]);
const openSections = ref([]);
const isRestored = ref(false);

const copy = sections =>
  sections.map(({ name, label, isShown, items }) => ({
    name,
    label,
    isShown,
    items: items.map(item => ({
      name: item.name,
      label: item.label,
      icon: item.icon,
      isShown: item.isShown,
    })),
  }));
const signature = sections =>
  JSON.stringify(
    sections.map(({ name, isShown, items }) => [
      name,
      isShown,
      items.map(item => [item.name, item.isShown]),
    ])
  );
const isDefault = computed(
  () => signature(draft.value) === signature(props.defaultSections)
);

const open = () => {
  draft.value = copy(props.sections);
  openSections.value = [];
  isRestored.value = false;
  dialog.value.open();
};

const restore = () => {
  draft.value = copy(props.defaultSections);
  isRestored.value = true;
};

const canRestore = computed(
  () => !isDefault.value || (props.hasSavedLayout && !isRestored.value)
);

const save = () => {
  emit('save', {
    sections: draft.value,
    isDefault: isDefault.value,
    isRestored: isRestored.value,
  });
  dialog.value.close();
};

const move = (list, index, step) => {
  const [entry] = list.splice(index, 1);
  list.splice(index + step, 0, entry);
};

const toggleOpen = name => {
  openSections.value = openSections.value.includes(name)
    ? openSections.value.filter(section => section !== name)
    : [...openSections.value, name];
};

const shownCount = ({ items }) => items.filter(item => item.isShown).length;

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="lg"
    :title="$t('NAV_HUB.ORGANIZE.TITLE')"
    :description="$t('NAV_HUB.ORGANIZE.DESCRIPTION')"
    :confirm-button-label="$t('NAV_HUB.ORGANIZE.SAVE')"
    @confirm="save"
  >
    <div
      ref="scroller"
      class="-mx-2 overflow-y-auto max-h-[calc(100dvh-20rem)] min-h-40"
    >
      <Draggable
        v-model="draft"
        item-key="name"
        tag="ul"
        class="grid gap-1 p-0 m-0 list-none"
        handle="[data-drag='section']"
        ghost-class="opacity-40"
        :scroll="scroller"
      >
        <template #item="{ element: section, index }">
          <li class="min-w-0" :data-organize-section="section.name">
            <SidebarOrganizerRow
              v-model:is-shown="section.isShown"
              kind="section"
              :label="section.label"
              :is-first="index === 0"
              :is-last="index === draft.length - 1"
              @move="move(draft, index, $event)"
            >
              <button
                type="button"
                class="flex items-center flex-1 min-w-0 gap-2 py-2 text-start"
                :aria-expanded="openSections.includes(section.name)"
                :disabled="!section.items.length"
                @click="toggleOpen(section.name)"
              >
                <span
                  class="flex-shrink-0 size-3.5 text-n-slate-11"
                  :class="[
                    openSections.includes(section.name)
                      ? 'i-lucide-chevron-down'
                      : 'i-lucide-chevron-right rtl:rotate-180',
                    { invisible: !section.items.length },
                  ]"
                />
                <span class="min-w-0">
                  <span class="block font-medium break-words">
                    {{ section.label }}
                  </span>
                  <span
                    v-if="!section.isShown"
                    class="block text-xs text-n-slate-11"
                  >
                    {{ $t('NAV_HUB.ORGANIZE.GROUP_HIDDEN') }}
                  </span>
                  <span
                    v-else-if="section.items.length"
                    class="block text-xs text-n-slate-11"
                  >
                    {{
                      $t('NAV_HUB.ORGANIZE.SHOWN', {
                        shown: shownCount(section),
                        total: section.items.length,
                      })
                    }}
                  </span>
                </span>
              </button>
            </SidebarOrganizerRow>
            <Draggable
              v-if="openSections.includes(section.name)"
              v-model="section.items"
              item-key="name"
              tag="ul"
              class="grid gap-0.5 p-0 m-0 mb-2 ms-4 list-none"
              handle="[data-drag='item']"
              ghost-class="opacity-40"
              :scroll="scroller"
            >
              <template #item="{ element: item, index: itemIndex }">
                <li class="min-w-0" :data-organize-item="item.name">
                  <SidebarOrganizerRow
                    v-model:is-shown="item.isShown"
                    kind="item"
                    :label="item.label"
                    :icon="item.icon"
                    :is-first="itemIndex === 0"
                    :is-last="itemIndex === section.items.length - 1"
                    @move="move(section.items, itemIndex, $event)"
                  />
                </li>
              </template>
            </Draggable>
          </li>
        </template>
      </Draggable>
    </div>
    <Button
      sm
      ghost
      slate
      type="button"
      icon="i-lucide-rotate-ccw"
      class="justify-self-start self-start -mt-2"
      :label="$t('NAV_HUB.ORGANIZE.RESTORE')"
      :disabled="!canRestore"
      @click="restore"
    />
  </Dialog>
</template>
