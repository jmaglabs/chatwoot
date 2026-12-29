<script setup>
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import Avatar from 'dashboard/components-next/avatar/Avatar.vue';
import Checkbox from 'dashboard/components-next/checkbox/Checkbox.vue';
import Label from 'dashboard/components-next/label/Label.vue';

const props = defineProps({
  // Row built by buildThreadRow (helpers/threadFormat.js).
  row: { type: Object, required: true },
  to: { type: [Object, String], required: true },
  selected: { type: Boolean, default: false },
  labelColors: { type: Object, default: () => ({}) },
  // Emails of the provider's folders: only read, without selection or star.
  readOnly: { type: Boolean, default: false },
});

const emit = defineEmits(['toggleSelect', 'toggleStar']);

const MAX_VISIBLE_LABELS = 2;

const { t } = useI18n();

const subject = computed(
  () => props.row.subject || t('WEBMAIL.LIST.NO_SUBJECT')
);

const correspondent = computed(() =>
  props.row.isRecipient
    ? t('WEBMAIL.LIST.TO', { name: props.row.correspondentName })
    : props.row.correspondentName
);

const visibleLabels = computed(() =>
  props.row.labels.slice(0, MAX_VISIBLE_LABELS).map(title => ({
    title,
    color: props.labelColors[title] || null,
  }))
);

const hiddenLabelCount = computed(() =>
  Math.max(0, props.row.labels.length - MAX_VISIBLE_LABELS)
);

const starLabel = computed(() =>
  props.row.starred ? t('WEBMAIL.LIST.UNSTAR') : t('WEBMAIL.LIST.STAR')
);
</script>

<template>
  <li
    class="group flex items-center gap-0.5 border-b border-n-weak px-1 transition-colors md:px-2"
    :class="selected ? 'bg-n-alpha-2' : 'hover:bg-n-alpha-1'"
    :data-test="`thread-row-${row.id}`"
  >
    <label
      v-if="!readOnly"
      class="grid size-8 flex-shrink-0 cursor-pointer place-items-center"
      :title="t('WEBMAIL.LIST.SELECT_THREAD', { subject })"
    >
      <span class="sr-only">
        {{ t('WEBMAIL.LIST.SELECT_THREAD', { subject }) }}
      </span>
      <Checkbox
        :model-value="selected"
        @update:model-value="emit('toggleSelect', row.id)"
      />
    </label>
    <button
      v-if="!readOnly"
      type="button"
      class="grid size-8 flex-shrink-0 place-items-center rounded-lg hover:bg-n-alpha-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      :aria-pressed="row.starred"
      :aria-label="starLabel"
      :title="starLabel"
      data-test="thread-star"
      @click="emit('toggleStar', row)"
    >
      <span
        class="size-4"
        :class="
          row.starred
            ? 'i-ri-star-fill text-n-brand'
            : 'i-ri-star-line text-n-slate-10'
        "
      />
    </button>
    <router-link
      :to="to"
      class="flex min-w-0 flex-1 items-center gap-3 rounded-lg px-1 py-2 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
      data-test="thread-link"
    >
      <Avatar
        :name="row.correspondentName || row.correspondentEmail || '?'"
        :src="row.avatarUrl"
        :size="28"
        rounded-full
        class="hidden flex-shrink-0 sm:inline-flex"
      />
      <div
        class="flex min-w-0 flex-1 flex-col gap-0.5 md:flex-row md:items-center md:gap-3"
      >
        <span
          class="flex min-w-0 items-center gap-1 text-sm md:w-48 md:flex-shrink-0"
          :class="
            row.unread ? 'font-semibold text-n-slate-12' : 'text-n-slate-11'
          "
        >
          <span v-if="row.unread" class="sr-only">
            {{ t('WEBMAIL.LIST.UNREAD') }}
          </span>
          <span class="truncate" :title="row.correspondentEmail">
            {{ correspondent }}
          </span>
          <span
            v-if="row.messagesCount > 1"
            class="flex-shrink-0 text-xs font-normal text-n-slate-10"
          >
            {{ row.messagesCount }}
          </span>
        </span>
        <span class="min-w-0 flex-1 truncate text-sm">
          <span
            :class="
              row.unread ? 'font-semibold text-n-slate-12' : 'text-n-slate-12'
            "
            data-test="thread-subject"
          >
            {{ subject }}
          </span>
          <span v-if="row.snippet" class="text-n-slate-11">
            — {{ row.snippet }}
          </span>
        </span>
      </div>
      <div class="flex flex-shrink-0 items-center gap-1.5">
        <Label
          v-for="label in visibleLabels"
          :key="label.title"
          :label="label"
          compact
          class="hidden lg:inline-flex"
        />
        <span
          v-if="hiddenLabelCount"
          class="hidden text-xs text-n-slate-11 lg:inline"
        >
          {{ t('WEBMAIL.LIST.MORE_LABELS', { count: hiddenLabelCount }) }}
        </span>
        <span
          v-if="row.inboxName"
          class="hidden h-5 max-w-[10rem] items-center truncate rounded-md bg-n-alpha-2 px-1.5 text-xs text-n-slate-11 md:inline-flex"
          :title="row.inboxName"
          data-test="thread-inbox"
        >
          {{ row.inboxName }}
        </span>
        <span
          v-if="row.hasAttachments"
          class="i-lucide-paperclip size-4 text-n-slate-11"
          role="img"
          :aria-label="t('WEBMAIL.LIST.HAS_ATTACHMENTS')"
          :title="t('WEBMAIL.LIST.HAS_ATTACHMENTS')"
        />
        <time
          class="min-w-[3.5rem] text-xs ltr:text-right rtl:text-left"
          :class="
            row.unread ? 'font-semibold text-n-slate-12' : 'text-n-slate-11'
          "
          :title="row.dateTitle"
        >
          {{ row.date }}
        </time>
      </div>
    </router-link>
  </li>
</template>
