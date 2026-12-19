<script setup>
import { computed, nextTick, onBeforeUnmount, reactive, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import InboxHealthAPI from 'dashboard/api/inboxHealth';
import { useAlert } from 'dashboard/composables';

import Avatar from 'next/avatar/Avatar.vue';
import Button from 'next/button/Button.vue';
import Dialog from 'next/dialog/Dialog.vue';
import Input from 'next/input/Input.vue';
import Select from 'next/select/Select.vue';
import TextArea from 'next/textarea/TextArea.vue';

const props = defineProps({
  inboxId: { type: Number, required: true },
  // The profile as Meta returned it, from the health data of the inbox.
  profile: { type: Object, required: true },
  displayName: { type: String, required: true },
});

const emit = defineEmits(['updated']);

const { t } = useI18n();

const BASE_KEY = 'INBOX_MGMT.ACCOUNT_HEALTH.BUSINESS_PROFILE.EDIT';
const TEXT_FIELDS = ['about', 'description', 'address', 'email', 'websites'];
const VERTICALS = [
  'AUTO',
  'BEAUTY',
  'APPAREL',
  'EDU',
  'ENTERTAIN',
  'EVENT_PLAN',
  'FINANCE',
  'GROCERY',
  'GOVT',
  'HOTEL',
  'HEALTH',
  'NONPROFIT',
  'PROF_SERVICES',
  'RETAIL',
  'TRAVEL',
  'RESTAURANT',
  'ALCOHOL',
  'ONLINE_GAMBLING',
  'PHYSICAL_GAMBLING',
  'OTC_DRUGS',
  'OTHER',
];
const ADDRESS_LIMIT = 256;
// Same rules as Whatsapp::BusinessProfiles::UpdateService. The size is our own limit, Meta documents none.
const PICTURE_TYPES = ['image/jpeg', 'image/png'];
const PICTURE_MAX_MEGABYTES = 5;

const dialogRef = ref(null);
const fileInputRef = ref(null);
const resultRef = ref(null);
const form = reactive({});
// What is at Meta now. Only the fields that differ from it are sent.
const current = reactive({});
const picture = ref(null);
const pictureUrl = ref('');
const pictureError = ref('');
const isEmailInvalid = ref(false);
const isSaving = ref(false);
const saved = ref([]);
const failed = ref([]);

const splitSites = text =>
  text
    .split('\n')
    .map(site => site.trim())
    .filter(Boolean);

const readField = (profile, field) => {
  if (field === 'websites')
    return (profile.websites || []).filter(Boolean).join('\n');
  // Meta also returns UNDEFINED and NOT_A_BIZ, which nobody can choose.
  if (field === 'vertical')
    return VERTICALS.includes(profile.vertical) ? profile.vertical : '';
  return profile[field] || '';
};

const normalize = (field, value) =>
  field === 'websites' ? splitSites(value).join('\n') : value.trim();

const fieldLabel = field => t(`${BASE_KEY}.FIELDS.${field.toUpperCase()}`);

const verticalOptions = computed(() =>
  VERTICALS.map(value => ({
    value,
    label: t(`INBOX_MGMT.ACCOUNT_HEALTH.BUSINESS_PROFILE.VERTICALS.${value}`),
  }))
);

const changedFields = computed(() =>
  [...TEXT_FIELDS, 'vertical'].filter(
    field =>
      normalize(field, form[field] || '') !==
      normalize(field, current[field] || '')
  )
);

const hasChanges = computed(
  () => changedFields.value.length > 0 || !!picture.value
);

const willBeCleared = field =>
  changedFields.value.includes(field) && !normalize(field, form[field]);

const hasFailed = field => failed.value.some(item => item.field === field);

const isRefused = field => field === 'email' && isEmailInvalid.value;

const messageType = field =>
  hasFailed(field) || isRefused(field) ? 'error' : 'info';

// The browser still holds the form, but its own warning is in the language of the browser.
const refuseEmail = event => {
  event.target.focus();
  isEmailInvalid.value = true;
};

const removePicture = () => {
  if (pictureUrl.value) URL.revokeObjectURL(pictureUrl.value);
  picture.value = null;
  pictureUrl.value = '';
  pictureError.value = '';
};

const choosePicture = event => {
  const [file] = event.target.files;
  // So the same file can be chosen again.
  event.target.value = '';
  if (!file) return;

  removePicture();
  if (!PICTURE_TYPES.includes(file.type)) {
    pictureError.value = t(`${BASE_KEY}.PICTURE_TYPE_ERROR`);
  } else if (file.size > PICTURE_MAX_MEGABYTES * 1024 * 1024) {
    pictureError.value = t(`${BASE_KEY}.PICTURE_SIZE_ERROR`, {
      size: PICTURE_MAX_MEGABYTES,
    });
  } else {
    picture.value = file;
    pictureUrl.value = URL.createObjectURL(file);
  }
};

const loadFields = (profile, fields) => {
  fields.forEach(field => {
    current[field] = readField(profile, field);
    form[field] = current[field];
  });
};

const open = () => {
  removePicture();
  saved.value = [];
  failed.value = [];
  isEmailInvalid.value = false;
  loadFields(props.profile, [...TEXT_FIELDS, 'vertical']);
  dialogRef.value.open();
};

// Returns the profile Meta gave back after saving, or null.
const send = async (fields, formData) => {
  try {
    const { data } = await InboxHealthAPI.updateBusinessProfile(
      props.inboxId,
      formData
    );
    saved.value.push(...data.saved);
    failed.value.push(...data.failed);
    return data.business_profile;
  } catch (error) {
    // No answer, so nobody knows what Meta did with these fields.
    const reason = error.response?.data?.error;
    const message =
      typeof reason === 'string' ? reason : t(`${BASE_KEY}.REQUEST_ERROR`);
    failed.value.push(...fields.map(field => ({ field, message })));
    return null;
  }
};

const textsData = fields => {
  const formData = new FormData();
  fields.forEach(field => {
    if (field !== 'websites') {
      formData.append(field, form[field].trim());
      return;
    }
    const sites = splitSites(form.websites);
    // An empty item tells the server to clear the list.
    (sites.length ? sites : ['']).forEach(site =>
      formData.append('websites[]', site)
    );
  });
  return formData;
};

const pictureData = () => {
  const formData = new FormData();
  formData.append('picture', picture.value);
  return formData;
};

const save = async () => {
  if (isSaving.value || !hasChanges.value) return;

  isSaving.value = true;
  saved.value = [];
  failed.value = [];
  const fields = [...changedFields.value];
  let profile = null;
  // One request for the texts and another for the photo: a slow or refused photo never holds the texts.
  if (fields.length) profile = await send(fields, textsData(fields));
  if (picture.value)
    profile = (await send(['picture'], pictureData())) || profile;

  // Saved fields show what Meta returned. The others keep what was typed, to try again.
  const savedFields = saved.value.filter(field => field !== 'picture');
  if (profile) {
    loadFields(profile, savedFields);
    emit('updated', profile);
  } else {
    savedFields.forEach(field => {
      current[field] = form[field];
    });
  }
  if (saved.value.includes('picture')) removePicture();
  isSaving.value = false;

  if (failed.value.length) {
    await nextTick();
    resultRef.value?.scrollIntoView?.({ block: 'center' });
    return;
  }
  useAlert(t(`${BASE_KEY}.${profile ? 'SUCCESS' : 'SUCCESS_NOT_READ'}`));
  dialogRef.value.close();
};

onBeforeUnmount(removePicture);

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialogRef"
    width="xl"
    overflow-y-auto
    :title="t(`${BASE_KEY}.TITLE`)"
    :description="t(`${BASE_KEY}.DESCRIPTION`)"
    :confirm-button-label="t(`${BASE_KEY}.SAVE`)"
    :is-loading="isSaving"
    :disable-close="isSaving"
    :disable-confirm-button="!hasChanges"
    @confirm="save"
  >
    <fieldset :disabled="isSaving" class="flex flex-col min-w-0 gap-4">
      <div class="flex gap-4 items-center">
        <Avatar
          :src="pictureUrl || profile.profile_picture_url || ''"
          :name="displayName"
          :size="72"
          rounded-full
          class="shrink-0 [&_img]:size-full [&_img]:object-cover"
        />
        <div class="flex flex-col gap-2 min-w-0">
          <div class="flex flex-wrap gap-2">
            <Button
              type="button"
              size="sm"
              color="slate"
              variant="faded"
              icon="i-lucide-image-up"
              :label="t(`${BASE_KEY}.CHANGE_PICTURE`)"
              @click="fileInputRef.click()"
            />
            <Button
              v-if="picture"
              type="button"
              size="sm"
              color="slate"
              variant="ghost"
              :label="t(`${BASE_KEY}.UNDO_PICTURE`)"
              @click="removePicture"
            />
          </div>
          <input
            ref="fileInputRef"
            type="file"
            class="hidden"
            :accept="PICTURE_TYPES.join(',')"
            :aria-label="t(`${BASE_KEY}.CHANGE_PICTURE`)"
            @change="choosePicture"
          />
          <p v-if="pictureError" class="mb-0 text-sm text-n-ruby-11">
            {{ pictureError }}
          </p>
          <p v-else class="mb-0 text-sm text-n-slate-11">
            {{
              picture
                ? t(`${BASE_KEY}.PICTURE_PREVIEW`)
                : t(`${BASE_KEY}.PICTURE_HELP`, { size: PICTURE_MAX_MEGABYTES })
            }}
          </p>
        </div>
      </div>

      <div
        v-for="field in TEXT_FIELDS"
        :key="field"
        class="flex flex-col gap-1"
      >
        <Input
          v-if="field === 'about' || field === 'email'"
          :id="`whatsapp-profile-${field}`"
          v-model="form[field]"
          :type="field === 'email' ? 'email' : 'text'"
          :label="fieldLabel(field)"
          :message="isRefused(field) ? t(`${BASE_KEY}.EMAIL_ERROR`) : ''"
          :message-type="messageType(field)"
          :disabled="isSaving"
          @invalid.prevent="refuseEmail"
          @input="isEmailInvalid = false"
        />
        <TextArea
          v-else
          :id="`whatsapp-profile-${field}`"
          v-model="form[field]"
          :label="fieldLabel(field)"
          :placeholder="
            field === 'websites' ? t(`${BASE_KEY}.WEBSITES_PLACEHOLDER`) : ''
          "
          :message-type="messageType(field)"
          :show-character-count="field === 'address'"
          :max-length="ADDRESS_LIMIT"
          :disabled="isSaving"
          auto-height
          min-height="2.5rem"
        />
        <p v-if="willBeCleared(field)" class="mb-0 text-sm text-n-amber-11">
          {{ t(`${BASE_KEY}.WILL_BE_CLEARED`) }}
        </p>
        <p
          v-else-if="field === 'websites'"
          class="mb-0 text-sm text-n-slate-11"
        >
          {{ t(`${BASE_KEY}.WEBSITES_HELP`) }}
        </p>
      </div>

      <div class="flex flex-col gap-1">
        <label
          for="whatsapp-profile-vertical"
          class="mb-0.5 text-sm font-medium text-n-slate-12"
        >
          {{ fieldLabel('vertical') }}
        </label>
        <Select
          id="whatsapp-profile-vertical"
          v-model="form.vertical"
          :options="verticalOptions"
          :placeholder="t(`${BASE_KEY}.VERTICAL_PLACEHOLDER`)"
          :disabled="isSaving"
        />
      </div>
    </fieldset>

    <p class="mb-0 text-sm text-n-slate-11">
      {{ t(`${BASE_KEY}.DISPLAY_NAME_NOTE`) }}
    </p>

    <div
      v-if="failed.length && !isSaving"
      ref="resultRef"
      role="alert"
      class="flex flex-col gap-2 p-3 text-sm rounded-lg border border-n-ruby-6 bg-n-ruby-3 text-n-slate-12"
    >
      <p v-if="saved.length" class="mb-0 break-words">
        <span class="font-medium">{{ t(`${BASE_KEY}.SAVED`) }}</span>
        {{ saved.map(fieldLabel).join(', ') }}
      </p>
      <p class="mb-0 font-medium">{{ t(`${BASE_KEY}.NOT_SAVED`) }}</p>
      <ul class="flex flex-col gap-1 mb-0 list-disc ltr:ml-4 rtl:mr-4">
        <li v-for="item in failed" :key="item.field" class="break-words">
          <span class="font-medium">{{ `${fieldLabel(item.field)}:` }}</span>
          {{ item.message }}
        </li>
      </ul>
    </div>
  </Dialog>
</template>
