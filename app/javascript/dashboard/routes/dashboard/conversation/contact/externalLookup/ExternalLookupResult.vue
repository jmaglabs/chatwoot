<script setup>
// Shows a record found in the external system. Everything is plain text: the answer comes
// from another company's system, so no v-html and only https links.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { toIntlLocale } from './intlLocale';

const props = defineProps({
  data: { type: Object, required: true },
});

const { t, locale } = useI18n();

const BADGE_CLASSES = {
  green: 'bg-n-teal-2 text-n-teal-11 outline-n-teal-4',
  yellow: 'bg-n-amber-2 text-n-amber-11 outline-n-amber-4',
  red: 'bg-n-ruby-2 text-n-ruby-11 outline-n-ruby-4',
  gray: 'bg-n-alpha-2 text-n-slate-11 outline-n-weak',
};

const isSafeLink = value => {
  try {
    const url = new URL(value);
    return url.protocol === 'https:' && !url.username && !url.password;
  } catch {
    return false;
  }
};

const formatDate = value => {
  if (!/^\d{4}-\d{2}-\d{2}/.test(value)) return value;
  const date = new Date(value.length === 10 ? `${value}T00:00:00` : value);
  if (Number.isNaN(date.getTime())) return value;
  return value.length === 10
    ? date.toLocaleDateString(toIntlLocale(locale.value))
    : date.toLocaleString(toIntlLocale(locale.value));
};

const formatNumber = value => {
  const number = Number(value);
  return value !== '' && Number.isFinite(number)
    ? number.toLocaleString(toIntlLocale(locale.value))
    : value;
};

const fields = computed(() =>
  (props.data.fields || []).map((field, index) => {
    const type =
      field.type === 'link' && !isSafeLink(field.value) ? 'text' : field.type;
    let display = field.value;
    if (type === 'date') display = formatDate(field.value);
    if (type === 'number') display = formatNumber(field.value);
    return {
      key: `${index}-${field.label}`,
      label: field.label,
      value: field.value,
      display,
      type,
      badgeClass: BADGE_CLASSES[field.color] || BADGE_CLASSES.gray,
    };
  })
);

const profileUrl = computed(() =>
  isSafeLink(props.data.profile_url) ? props.data.profile_url : ''
);
</script>

<template>
  <div class="flex flex-col gap-3 min-w-0" data-testid="external-lookup-result">
    <div class="flex flex-col gap-0.5 min-w-0">
      <span
        class="text-sm font-medium text-n-slate-12 break-words"
        data-testid="external-lookup-name"
      >
        {{ data.name }}
      </span>
      <span
        v-if="data.external_id"
        class="text-xs text-n-slate-11 [overflow-wrap:anywhere]"
        data-testid="external-lookup-external-id"
      >
        {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.EXTERNAL_ID') }}:
        {{ data.external_id }}
      </span>
    </div>
    <dl v-if="fields.length" class="flex flex-col gap-2 m-0">
      <div
        v-for="field in fields"
        :key="field.key"
        class="flex flex-col gap-0.5 min-w-0"
        data-testid="external-lookup-field"
      >
        <dt class="text-xs text-n-slate-11 break-words">{{ field.label }}</dt>
        <dd class="m-0 text-sm text-n-slate-12 min-w-0 break-words">
          <span
            v-if="field.type === 'badge'"
            class="inline-flex items-center max-w-full px-1.5 py-0.5 rounded-md outline outline-1 -outline-offset-1 text-xs break-words"
            :class="field.badgeClass"
            data-testid="external-lookup-field-badge"
          >
            {{ field.value }}
          </span>
          <a
            v-else-if="field.type === 'link'"
            :href="field.value"
            target="_blank"
            rel="noopener noreferrer nofollow"
            class="text-n-blue-11 hover:underline [overflow-wrap:anywhere]"
          >
            {{ field.value }}
          </a>
          <span v-else>{{ field.display }}</span>
        </dd>
      </div>
    </dl>
    <a
      v-if="profileUrl"
      :href="profileUrl"
      target="_blank"
      rel="noopener noreferrer nofollow"
      class="inline-flex items-center gap-1 self-start text-sm text-n-blue-11 hover:underline"
      data-testid="external-lookup-profile-link"
    >
      <span class="i-lucide-external-link size-3.5" aria-hidden="true" />
      {{ t('EXTERNAL_CONTACT_LOOKUP.PANEL.OPEN_PROFILE') }}
    </a>
  </div>
</template>
