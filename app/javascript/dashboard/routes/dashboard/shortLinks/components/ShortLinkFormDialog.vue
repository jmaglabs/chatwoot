<script setup>
// Creates a short link or changes one. The ending is chosen on creation only:
// what was already sent keeps opening the same link.
import { computed, nextTick, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import ShortLinksAPI from 'dashboard/api/shortLinks';
import { useNumberFormatter } from 'shared/composables/useNumberFormatter';
import {
  EXACT_TEXT,
  MAX_CLICKS,
  MAX_ENDING,
  MAX_TAG,
  MAX_TITLE,
  MAX_URL,
  TAGS,
  fromLocalInput,
  isEndingValid,
  onlyDigits,
  plainAddress,
  readClickLimit,
  tidyEnding,
  tidyTag,
  toLocalInput,
} from 'dashboard/helper/shortLinks';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';

const props = defineProps({
  // The address of the links of the installation, without the last bar.
  baseUrl: { type: String, default: '' },
});

const emit = defineEmits(['saved']);

const { t } = useI18n();
const { formatFullNumber } = useNumberFormatter();

const emptyForm = () => ({
  destination_url: '',
  title: '',
  slug: '',
  expires: '',
  max_clicks: '',
  ...Object.fromEntries(TAGS.map(tag => [tag, ''])),
});
const NO_REFUSAL = { text: '', fields: [] };

const dialogRef = ref(null);
const fieldsRef = ref(null);
const form = reactive(emptyForm());
const touched = reactive({});
const editing = ref(null);
const expiresBefore = ref('');
const limitBefore = ref(null);
const hasCampaign = ref(false);
const attempted = ref(false);
const isSaving = ref(false);
// What the server refused: its text and the fields it is about.
const refusal = ref(NO_REFUSAL);
// What was already typed in other links, to suggest.
const typed = ref({ campaigns: [], sources: [], mediums: [] });

const tagFields = computed(() => [
  {
    tag: 'utm_campaign',
    label: t('SHORT_LINKS.FORM.CAMPAIGN.NAME'),
    placeholder: t('SHORT_LINKS.FORM.CAMPAIGN.NAME_PLACEHOLDER'),
    list: 'campaigns',
  },
  {
    tag: 'utm_source',
    label: t('SHORT_LINKS.FORM.CAMPAIGN.SOURCE'),
    placeholder: t('SHORT_LINKS.FORM.CAMPAIGN.SOURCE_PLACEHOLDER'),
    list: 'sources',
  },
  {
    tag: 'utm_medium',
    label: t('SHORT_LINKS.FORM.CAMPAIGN.MEDIUM'),
    placeholder: t('SHORT_LINKS.FORM.CAMPAIGN.MEDIUM_PLACEHOLDER'),
    list: 'mediums',
  },
  { tag: 'utm_term', label: t('SHORT_LINKS.FORM.CAMPAIGN.TERM') },
  { tag: 'utm_content', label: t('SHORT_LINKS.FORM.CAMPAIGN.CONTENT') },
]);

const isNew = computed(() => !editing.value);
const ending = computed(() => tidyEnding(form.slug));
const address = computed(() => {
  if (editing.value) return plainAddress(editing.value.short_url);
  return ending.value && isEndingValid(ending.value) && props.baseUrl
    ? plainAddress(`${props.baseUrl}/${ending.value}`)
    : '';
});
// A validity that was not touched stays as it is, even when it has passed: the
// server only asks a new one to be ahead.
const isExpiryNew = computed(() => form.expires !== expiresBefore.value);
// The limit of clicks as it will be sent: a number, nothing, or NaN for what is
// neither. Like the validity, it is only sent, and only checked, when changed.
const limit = computed(() => readClickLimit(form.max_clicks));
const isLimitNew = computed(() => limit.value !== limitBefore.value);
const clicksSoFar = computed(() => editing.value?.clicks_count || 0);
const limitHint = computed(() => {
  const hint = t('SHORT_LINKS.FORM.MAX_CLICKS_HINT');
  if (!clicksSoFar.value) return hint;
  const soFar = t(
    'SHORT_LINKS.FORM.MAX_CLICKS_SO_FAR',
    { count: formatFullNumber(clicksSoFar.value) },
    clicksSoFar.value
  );
  return `${hint} ${soFar}`;
});

const fieldErrors = computed(() => {
  const errors = {};
  if (!form.destination_url.trim()) {
    errors.destination_url = t('SHORT_LINKS.FORM.DESTINATION_REQUIRED');
  }
  if (isNew.value && !isEndingValid(form.slug)) {
    errors.slug = t('SHORT_LINKS.FORM.ENDING_INVALID');
  }
  if (
    isExpiryNew.value &&
    form.expires &&
    !(new Date(form.expires).getTime() > Date.now())
  ) {
    errors.expires = t('SHORT_LINKS.FORM.EXPIRES_PAST');
  }
  if (isLimitNew.value && Number.isNaN(limit.value)) {
    errors.max_clicks = t('SHORT_LINKS.FORM.MAX_CLICKS_INVALID', {
      max: formatFullNumber(MAX_CLICKS),
    });
  } else if (
    isLimitNew.value &&
    limit.value !== null &&
    limit.value <= clicksSoFar.value
  ) {
    // The count of the screen is never ahead of the real one: what is refused
    // here, the server refuses too.
    errors.max_clicks = t('SHORT_LINKS.FORM.MAX_CLICKS_REACHED');
  }
  return errors;
});

// The text of the server goes under the field when it is about one field of
// the form, and over the buttons otherwise.
const refusedField = computed(() => {
  const { fields } = refusal.value;
  return fields.length === 1 && fields[0] in form ? fields[0] : '';
});
const generalError = computed(() =>
  refusedField.value ? '' : refusal.value.text
);
const errorFor = field => {
  if (refusedField.value === field) return refusal.value.text;
  return attempted.value || touched[field]
    ? fieldErrors.value[field] || ''
    : '';
};
const isRefused = field =>
  Boolean(errorFor(field)) || refusal.value.fields.includes(field);
// What goes under a field: its error, nothing when the error is over the
// buttons, or the tip of the field.
const messageFor = (field, hint = '') => {
  if (isRefused(field)) return errorFor(field);
  return hint;
};
const fieldState = (field, hint) => ({
  message: messageFor(field, hint),
  messageType: isRefused(field) ? 'error' : 'info',
  'data-refused': isRefused(field) ? '' : undefined,
});

const touch = field => {
  touched[field] = true;
};
// The refusal of the server is of what was sent: it leaves when that changes.
const forget = field => {
  if (refusal.value.fields.includes(field)) refusal.value = NO_REFUSAL;
};
const clearExpires = () => {
  form.expires = '';
  forget('expires');
};
// The field of the limit shows the digits only. It is written here and not
// left to the next drawing, which skips a value that ends as it was before.
const typeLimit = event => {
  const digits = onlyDigits(event.target.value);
  if (event.target.value !== digits) event.target.value = digits;
  form.max_clicks = digits;
  forget('max_clicks');
};
const tidy = tag => {
  form[tag] = tidyTag(form[tag]);
};

const loadTyped = async () => {
  try {
    const { data } = await ShortLinksAPI.campaigns();
    typed.value = {
      campaigns: data.payload.map(({ name }) => name),
      sources: data.meta.sources,
      mediums: data.meta.mediums,
    };
  } catch {
    // Suggestions only: the form works without them.
  }
};

const open = (link = null) => {
  editing.value = link;
  Object.assign(form, emptyForm());
  if (link) {
    Object.assign(form, {
      destination_url: link.destination_url,
      title: link.title || '',
      slug: link.slug,
      expires: toLocalInput(link.expires_at),
      max_clicks: link.max_clicks ? String(link.max_clicks) : '',
      ...Object.fromEntries(TAGS.map(tag => [tag, link[tag] || ''])),
    });
  }
  expiresBefore.value = form.expires;
  limitBefore.value = readClickLimit(form.max_clicks);
  hasCampaign.value = TAGS.some(tag => form[tag]);
  Object.keys(touched).forEach(key => delete touched[key]);
  attempted.value = false;
  refusal.value = NO_REFUSAL;
  dialogRef.value?.open();
  loadTyped();
};

const payload = () => {
  const data = {
    destination_url: form.destination_url.trim(),
    title: form.title.trim(),
    ...Object.fromEntries(TAGS.map(tag => [tag, tidyTag(form[tag])])),
  };
  if (isNew.value) data.slug = ending.value;
  if (isExpiryNew.value) data.expires_at = fromLocalInput(form.expires);
  if (isLimitNew.value) data.max_clicks = limit.value;
  return data;
};

const showFirstError = async () => {
  await nextTick();
  fieldsRef.value
    ?.querySelector('[data-refused]')
    ?.scrollIntoView?.({ block: 'center' });
};

const save = async () => {
  if (isSaving.value) return;
  attempted.value = true;
  refusal.value = NO_REFUSAL;
  if (Object.keys(fieldErrors.value).length) {
    showFirstError();
    return;
  }
  isSaving.value = true;
  try {
    const { data } = isNew.value
      ? await ShortLinksAPI.create(payload())
      : await ShortLinksAPI.update(editing.value.id, payload());
    dialogRef.value?.close();
    emit('saved', { link: data.payload, isNew: isNew.value });
  } catch (error) {
    const { message, attributes } = error?.response?.data || {};
    refusal.value = {
      text: message || t('SHORT_LINKS.FORM.ERROR'),
      fields: (attributes || []).map(name =>
        name === 'expires_at' ? 'expires' : name
      ),
    };
    showFirstError();
  } finally {
    isSaving.value = false;
  }
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    :title="
      isNew ? t('SHORT_LINKS.FORM.NEW_TITLE') : t('SHORT_LINKS.FORM.EDIT_TITLE')
    "
    :confirm-button-label="
      isNew ? t('SHORT_LINKS.FORM.CREATE') : t('SHORT_LINKS.FORM.SAVE')
    "
    :cancel-button-label="t('SHORT_LINKS.FORM.CANCEL')"
    :is-loading="isSaving"
    width="xl"
    overflow-y-auto
    @confirm="save"
  >
    <div
      ref="fieldsRef"
      class="flex flex-col min-w-0 gap-4"
      :class="EXACT_TEXT"
      data-testid="short-link-form"
    >
      <!-- Not type="url": an address typed without https:// is a valid one. -->
      <Input
        v-model="form.destination_url"
        inputmode="url"
        autocomplete="off"
        autocapitalize="none"
        spellcheck="false"
        :autofocus="isNew"
        :maxlength="MAX_URL"
        :label="t('SHORT_LINKS.FORM.DESTINATION')"
        :placeholder="t('SHORT_LINKS.FORM.DESTINATION_PLACEHOLDER')"
        v-bind="
          fieldState('destination_url', t('SHORT_LINKS.FORM.DESTINATION_HINT'))
        "
        data-testid="short-link-destination"
        @input="forget('destination_url')"
        @blur="touch('destination_url')"
      />
      <Input
        v-model="form.title"
        autocomplete="off"
        :maxlength="MAX_TITLE"
        :label="t('SHORT_LINKS.FORM.NAME')"
        :placeholder="t('SHORT_LINKS.FORM.NAME_PLACEHOLDER')"
        v-bind="fieldState('title', t('SHORT_LINKS.FORM.NAME_HINT'))"
        data-testid="short-link-name"
        @input="forget('title')"
      />
      <div class="flex flex-col min-w-0 gap-1">
        <Input
          v-if="isNew"
          v-model="form.slug"
          autocomplete="off"
          autocapitalize="none"
          spellcheck="false"
          :maxlength="MAX_ENDING"
          :label="t('SHORT_LINKS.FORM.ENDING')"
          :placeholder="t('SHORT_LINKS.FORM.ENDING_PLACEHOLDER')"
          v-bind="fieldState('slug', t('SHORT_LINKS.FORM.ENDING_HINT'))"
          data-testid="short-link-ending"
          @input="forget('slug')"
          @blur="touch('slug')"
        />
        <p
          v-if="address"
          class="mb-0 text-sm text-n-slate-11 [overflow-wrap:anywhere]"
          data-testid="short-link-address"
        >
          {{ t('SHORT_LINKS.FORM.ADDRESS') }}
          <span class="font-medium text-n-slate-12">{{ address }}</span>
        </p>
        <p v-if="!isNew" class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('SHORT_LINKS.FORM.ENDING_FIXED') }}
        </p>
      </div>
      <div class="flex flex-col min-w-0 gap-1">
        <Input
          v-model="form.expires"
          type="datetime-local"
          :label="t('SHORT_LINKS.FORM.EXPIRES')"
          v-bind="fieldState('expires', t('SHORT_LINKS.FORM.EXPIRES_HINT'))"
          data-testid="short-link-expires"
          @input="forget('expires')"
          @blur="touch('expires')"
        />
        <Button
          v-if="form.expires"
          type="button"
          variant="link"
          color="slate"
          size="sm"
          class="self-start"
          :label="t('SHORT_LINKS.FORM.EXPIRES_CLEAR')"
          data-testid="short-link-expires-clear"
          @click="clearExpires"
        />
      </div>
      <!-- Not type="number": it hands over nothing for what is not a number, and
        the link would be saved without the limit the person typed. -->
      <Input
        v-model="form.max_clicks"
        inputmode="numeric"
        autocomplete="off"
        :label="t('SHORT_LINKS.FORM.MAX_CLICKS')"
        :placeholder="t('SHORT_LINKS.FORM.MAX_CLICKS_PLACEHOLDER')"
        v-bind="fieldState('max_clicks', limitHint)"
        data-testid="short-link-max-clicks"
        @input="typeLimit"
        @blur="touch('max_clicks')"
      />

      <Button
        v-if="!hasCampaign"
        type="button"
        variant="faded"
        color="slate"
        size="sm"
        icon="i-lucide-megaphone"
        class="self-start"
        :label="t('SHORT_LINKS.FORM.CAMPAIGN.OPEN')"
        data-testid="short-link-campaign-open"
        @click="hasCampaign = true"
      />
      <fieldset
        v-else
        class="flex flex-col min-w-0 gap-3 p-3 m-0 border rounded-xl border-n-weak"
        data-testid="short-link-campaign"
      >
        <legend class="px-1 text-sm font-medium text-n-slate-12">
          {{ t('SHORT_LINKS.FORM.CAMPAIGN.TITLE') }}
        </legend>
        <p class="mb-0 text-xs break-words text-n-slate-11">
          {{ t('SHORT_LINKS.FORM.CAMPAIGN.HINT') }}
        </p>
        <div class="grid min-w-0 gap-3 sm:grid-cols-2">
          <template v-for="field in tagFields" :key="field.tag">
            <Input
              v-model="form[field.tag]"
              autocomplete="off"
              autocapitalize="none"
              spellcheck="false"
              :maxlength="MAX_TAG"
              :list="field.list ? `short-link-${field.list}` : undefined"
              :label="field.label"
              :placeholder="field.placeholder"
              v-bind="
                fieldState(
                  field.tag,
                  t('SHORT_LINKS.FORM.CAMPAIGN.CODE', { code: field.tag })
                )
              "
              :data-testid="`short-link-${field.tag}`"
              @input="forget(field.tag)"
              @blur="tidy(field.tag)"
            />
            <datalist v-if="field.list" :id="`short-link-${field.list}`">
              <option
                v-for="value in typed[field.list]"
                :key="value"
                :value="value"
              />
            </datalist>
          </template>
        </div>
      </fieldset>

      <p
        v-if="generalError"
        role="alert"
        class="mb-0 text-sm break-words text-n-ruby-11"
        data-refused
        data-testid="short-link-error"
      >
        {{ generalError }}
      </p>
    </div>
  </Dialog>
</template>
