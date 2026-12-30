<script setup>
import { computed, onMounted, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAlert } from 'dashboard/composables';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import GoogleBusinessAPI from 'dashboard/api/googleBusiness';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import TextArea from 'dashboard/components-next/textarea/TextArea.vue';
import Notice from '../../settings/googleBusiness/components/Notice.vue';
import LeaveGuard from '../../social/components/LeaveGuard.vue';
import { errorText, failureOf } from '../../instagramComments/errors';
import SpecialHours from './SpecialHours.vue';
import WeekHours from './WeekHours.vue';
import {
  CLOSED_PERMANENTLY,
  CLOSED_TEMPORARILY,
  DESCRIPTION_LIMIT,
  OPEN,
  changesOf,
  formOf,
} from '../details';

const props = defineProps({
  profileId: { type: Number, required: true },
});

// What Google has now is not what the person is looking at.
const STALE = ['profile_changed', 'profile_unconfirmed'];

const { t } = useI18n();
const { run, isPending } = useAbortableRequest();

// null until the first answer.
const details = ref(null);
const form = ref(null);
const loadError = ref('');
const failure = ref(null);
const isSaving = ref(false);
const dialog = ref(null);

const changes = computed(() =>
  form.value ? changesOf(details.value, form.value) : {}
);
const isDirty = computed(() => Object.keys(changes.value).length > 0);
/* eslint-disable @intlify/vue-i18n/no-dynamic-keys */
const changedNames = computed(() =>
  Object.entries(changes.value).map(([field, value]) => {
    const name = t(`GOOGLE_BUSINESS.DETAILS.FIELDS.${field.toUpperCase()}`);
    return value.length
      ? name
      : t('GOOGLE_BUSINESS.DETAILS.CONFIRM.EMPTIED', { name });
  })
);
const statuses = computed(() =>
  [OPEN, CLOSED_TEMPORARILY].map(value => ({
    value,
    label: t(`GOOGLE_BUSINESS.DETAILS.STATUS.${value.toUpperCase()}`),
  }))
);
/* eslint-enable @intlify/vue-i18n/no-dynamic-keys */
const notices = computed(() => {
  const { verified, pending, changed_by_google: changed } = details.value;
  return [
    !verified && t('GOOGLE_BUSINESS.DETAILS.NOTICES.NOT_VERIFIED'),
    pending && t('GOOGLE_BUSINESS.DETAILS.NOTICES.PENDING'),
    changed && t('GOOGLE_BUSINESS.DETAILS.NOTICES.CHANGED_BY_GOOGLE'),
  ].filter(Boolean);
});

const load = async () => {
  details.value = null;
  form.value = null;
  loadError.value = '';
  failure.value = null;
  try {
    const response = await run(signal =>
      GoogleBusinessAPI.getDetails(props.profileId, { signal })
    );
    if (!response) return;
    details.value = response.data;
    form.value = formOf(response.data);
  } catch (error) {
    loadError.value = errorText(error, t('GOOGLE_BUSINESS.DETAILS.LOAD_ERROR'));
  }
};
onMounted(load);

const undo = () => {
  form.value = formOf(details.value);
  failure.value = null;
};
const save = async () => {
  isSaving.value = true;
  failure.value = null;
  try {
    await GoogleBusinessAPI.updateDetails(props.profileId, {
      version: details.value.version,
      changes: changes.value,
    });
    useAlert(t('GOOGLE_BUSINESS.DETAILS.SAVED'));
    dialog.value.close();
    isSaving.value = false;
    await load();
  } catch (error) {
    failure.value = failureOf(error, t('GOOGLE_BUSINESS.REQUEST_ERROR'));
    dialog.value.close();
    isSaving.value = false;
  }
};
</script>

<template>
  <ListingState
    v-if="!form"
    :is-loading="isPending"
    :error="loadError"
    @retry="load"
  />
  <form
    v-else
    class="flex flex-col min-w-0 gap-6"
    @submit.prevent="dialog.open()"
  >
    <Notice v-for="notice in notices" :key="notice">{{ notice }}</Notice>

    <fieldset
      class="flex flex-col min-w-0 gap-6 p-0 m-0 border-0"
      :disabled="!details.verified || isSaving"
    >
      <Input
        id="google-title"
        v-model="form.title"
        :label="t('GOOGLE_BUSINESS.DETAILS.FIELDS.TITLE')"
        required
      />
      <div class="flex flex-col gap-1">
        <div class="grid gap-4 sm:grid-cols-3">
          <Input
            v-for="(_, index) in form.phones"
            :id="`google-phone-${index}`"
            :key="index"
            v-model="form.phones[index]"
            type="tel"
            :label="
              index
                ? t('GOOGLE_BUSINESS.DETAILS.OTHER_PHONE')
                : t('GOOGLE_BUSINESS.DETAILS.MAIN_PHONE')
            "
          />
        </div>
        <p class="mb-0 text-xs text-n-slate-11">
          {{ t('GOOGLE_BUSINESS.DETAILS.PHONES_HINT') }}
        </p>
      </div>
      <Input
        id="google-website"
        v-model="form.website"
        type="url"
        :label="t('GOOGLE_BUSINESS.DETAILS.FIELDS.WEBSITE')"
        :placeholder="t('SOCIAL_MEDIA.COMPOSE.LINK.PLACEHOLDER')"
      />
      <TextArea
        id="google-description"
        v-model="form.description"
        :label="t('GOOGLE_BUSINESS.DETAILS.FIELDS.DESCRIPTION')"
        :max-length="DESCRIPTION_LIMIT"
        show-character-count
        auto-height
        min-height="6rem"
        max-height="20rem"
      />

      <div class="flex flex-col gap-2">
        <label
          for="google-status"
          class="mb-0 text-sm font-medium text-n-slate-12"
        >
          {{ t('GOOGLE_BUSINESS.DETAILS.FIELDS.STATUS') }}
        </label>
        <p
          v-if="details.status === CLOSED_PERMANENTLY"
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ t('GOOGLE_BUSINESS.DETAILS.STATUS.CLOSED_PERMANENTLY') }}
        </p>
        <Select
          v-else
          id="google-status"
          v-model="form.status"
          :options="statuses"
          class="max-w-full [&>select]:max-w-full"
        />
      </div>

      <section class="flex flex-col gap-3" data-testid="google-week-hours">
        <div class="flex flex-col gap-1">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('GOOGLE_BUSINESS.DETAILS.FIELDS.HOURS') }}
          </h2>
          <p class="mb-0 text-xs text-n-slate-11">
            {{
              details.hours_editable
                ? t('GOOGLE_BUSINESS.DETAILS.HOURS.HINT')
                : t('GOOGLE_BUSINESS.DETAILS.HOURS.ON_GOOGLE')
            }}
          </p>
        </div>
        <WeekHours v-if="details.hours_editable" v-model="form.hours" />
      </section>
      <section class="flex flex-col gap-3" data-testid="google-special-hours">
        <div class="flex flex-col gap-1">
          <h2 class="mb-0 text-sm font-medium text-n-slate-12">
            {{ t('GOOGLE_BUSINESS.DETAILS.FIELDS.SPECIAL_HOURS') }}
          </h2>
          <p class="mb-0 text-xs text-n-slate-11">
            {{ t('GOOGLE_BUSINESS.DETAILS.SPECIAL_HOURS.HINT') }}
          </p>
        </div>
        <SpecialHours v-model="form.special_hours" />
      </section>
    </fieldset>

    <section
      class="flex flex-col gap-2 p-4 text-sm rounded-xl bg-n-solid-1 outline outline-1 -outline-offset-1 outline-n-container"
      data-testid="google-read-only"
    >
      <dl class="flex flex-col gap-2 m-0">
        <div v-if="details.address" class="flex flex-col">
          <dt class="text-xs text-n-slate-11">
            {{ t('GOOGLE_BUSINESS.DETAILS.ADDRESS') }}
          </dt>
          <dd class="m-0 break-words text-n-slate-12">
            {{ details.address }}
          </dd>
        </div>
        <div v-if="details.category" class="flex flex-col">
          <dt class="text-xs text-n-slate-11">
            {{ t('GOOGLE_BUSINESS.DETAILS.CATEGORY') }}
          </dt>
          <dd class="m-0 break-words text-n-slate-12">
            {{ details.category }}
          </dd>
        </div>
      </dl>
      <p class="mb-0 text-xs text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.DETAILS.ONLY_ON_GOOGLE') }}
      </p>
      <div class="flex flex-wrap gap-x-4 gap-y-1">
        <a
          v-if="details.maps_url"
          :href="details.maps_url"
          target="_blank"
          rel="noopener noreferrer"
          class="text-n-blue-11 hover:underline"
        >
          {{ t('GOOGLE_BUSINESS.DETAILS.SEE_ON_MAPS') }}
        </a>
        <a
          v-if="details.review_url"
          :href="details.review_url"
          target="_blank"
          rel="noopener noreferrer"
          class="text-n-blue-11 hover:underline"
        >
          {{ t('GOOGLE_BUSINESS.DETAILS.REVIEW_LINK') }}
        </a>
      </div>
    </section>

    <div
      v-if="failure"
      role="alert"
      class="flex flex-col items-start gap-3 p-3 text-sm rounded-xl bg-n-ruby-2 text-n-ruby-11"
      data-testid="google-details-error"
    >
      <span class="max-w-full break-words">{{ failure.text }}</span>
      <Button
        v-if="STALE.includes(failure.code)"
        type="button"
        size="sm"
        variant="faded"
        color="slate"
        :label="t('GOOGLE_BUSINESS.DETAILS.RELOAD')"
        data-testid="reload-details"
        @click="load"
      />
    </div>
    <div class="flex flex-wrap gap-3">
      <Button
        type="submit"
        :label="t('GOOGLE_BUSINESS.DETAILS.SAVE')"
        :disabled="!isDirty || !details.verified || isSaving"
        data-testid="save-details"
      />
      <Button
        v-if="isDirty"
        type="button"
        variant="faded"
        color="slate"
        :label="t('GOOGLE_BUSINESS.DETAILS.UNDO')"
        :disabled="isSaving"
        data-testid="undo-details"
        @click="undo"
      />
    </div>

    <Dialog
      ref="dialog"
      width="md"
      :title="t('GOOGLE_BUSINESS.DETAILS.CONFIRM.TITLE')"
      :description="t('GOOGLE_BUSINESS.DETAILS.CONFIRM.HINT')"
      :confirm-button-label="t('GOOGLE_BUSINESS.DETAILS.CONFIRM.ACTION')"
      :disable-close="isSaving"
      :is-loading="isSaving"
      @confirm="save"
    >
      <ul
        class="flex flex-col gap-1 ps-5 m-0 text-sm list-disc text-n-slate-12"
        data-testid="changed-fields"
      >
        <li v-for="name in changedNames" :key="name">{{ name }}</li>
      </ul>
    </Dialog>
    <LeaveGuard
      :is-dirty="isDirty"
      :hint="t('GOOGLE_BUSINESS.DETAILS.LEAVE_HINT')"
    />
  </form>
</template>
