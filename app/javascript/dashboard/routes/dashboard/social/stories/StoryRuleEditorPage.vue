<script setup>
// "Novo story automático", and the change of one.
import { computed, ref, watch } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRoute, useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLocale } from 'shared/composables/useLocale';
import SocialCollectionsAPI from 'dashboard/api/socialCollections';
import SocialStoryRulesAPI from 'dashboard/api/socialStoryRules';

import Button from 'dashboard/components-next/button/Button.vue';
import Input from 'dashboard/components-next/input/Input.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import Select from 'dashboard/components-next/select/Select.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmPageLayout from '../../crm/components/CrmPageLayout.vue';
import RadioOptions from '../../instagramComments/automations/RadioOptions.vue';
import LeaveGuard from '../components/LeaveGuard.vue';
import MediaPicker from '../components/MediaPicker.vue';
import NetworkChoice from '../components/NetworkChoice.vue';
import StoryLook from './StoryLook.vue';
import StoryPreview from './StoryPreview.vue';
import StoryTimes from './StoryTimes.vue';
import { timezoneName } from '../calendar';
import { mentionsText, namesIn } from './mentions';
import { SOCIAL_ROUTES } from '../social.routes';
import { useStoryEditor } from './useStoryEditor';

const COLLECTION = 'collection';
const FILE = 'file';
const NAME_MAX = 80;
const EVERY_DAY = [0, 1, 2, 3, 4, 5, 6];

const { t } = useI18n();
const route = useRoute();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { resolvedLocale } = useLocale();

const collections = ref([]);
const isUploading = ref(false);

const read = async (id, { inboxIds }) => {
  const [found, rules] = await Promise.all([
    SocialCollectionsAPI.get(),
    id && SocialStoryRulesAPI.get(),
  ]);
  collections.value = found.data.payload;
  if (!id)
    return {
      name: '',
      active: true,
      source: COLLECTION,
      collectionId: '',
      files: [],
      inboxIds,
      imageFormat: 'whole',
      mentions: '',
      weekdays: EVERY_DAY,
      times: ['09:00'],
    };
  const rule = rules.data.payload.find(item => item.id === Number(id));
  if (!rule) throw new Error();
  return {
    name: rule.name,
    active: rule.active,
    source: rule.file ? FILE : COLLECTION,
    collectionId: rule.collection?.id ?? '',
    files: rule.file ? [rule.file] : [],
    inboxIds: rule.inboxes.map(({ id: inboxId }) => inboxId),
    imageFormat: rule.image_format,
    mentions: mentionsText(rule.mentions),
    weekdays: rule.weekdays,
    times: rule.times,
  };
};
const write = (id, contents) => {
  const isFile = contents.source === FILE;
  const params = {
    name: contents.name,
    active: contents.active,
    file_id: (isFile && contents.files[0]?.id) || null,
    collection_id: (!isFile && contents.collectionId) || null,
    inbox_ids: contents.inboxIds,
    image_format: contents.imageFormat,
    mentions: namesIn(contents.mentions),
    weekdays: contents.weekdays,
    times: contents.times,
  };
  return id
    ? SocialStoryRulesAPI.update(id, params)
    : SocialStoryRulesAPI.create(params);
};

const {
  connections,
  timezone,
  form,
  usesInstagram,
  isDirty,
  isLoading,
  loadError,
  isSaving,
  saveError,
  load,
  reloadConnections,
  save,
} = useStoryEditor({
  read,
  write,
  loadErrorText: t('SOCIAL_STORIES.RULE_FORM.LOAD_ERROR'),
});

const backTo = computed(() => accountScopedRoute(SOCIAL_ROUTES.STORIES));
const usesFile = computed(() => form.value.source === FILE);
const file = computed(() => (usesFile.value ? form.value.files[0] : null));
const collection = computed(() =>
  collections.value.find(({ id }) => id === form.value.collectionId)
);
const emptyPreview = computed(() =>
  !usesFile.value && collection.value
    ? t('SOCIAL_STORIES.PREVIEW.COLLECTION', { name: collection.value.name })
    : t('SOCIAL_STORIES.PREVIEW.EMPTY')
);
const sources = computed(() => [
  {
    value: COLLECTION,
    label: t('SOCIAL_STORIES.RULE_FORM.SOURCE.COLLECTION'),
    hint: t('SOCIAL_STORIES.RULE_FORM.SOURCE.COLLECTION_HINT'),
  },
  {
    value: FILE,
    label: t('SOCIAL_STORIES.RULE_FORM.SOURCE.FILE'),
    hint: t('SOCIAL_STORIES.RULE_FORM.SOURCE.FILE_HINT'),
  },
]);
const collectionOptions = computed(() =>
  collections.value.map(({ id, name, files_count: count }) => ({
    value: id,
    label: t('SOCIAL_STORIES.RULE_FORM.COLLECTION_OPTION', { name, count }),
  }))
);

const submit = async () => {
  if (!(await save())) return;
  useAlert(t('SOCIAL_STORIES.RULE_FORM.SAVED'));
  router.push(backTo.value);
};

watch(
  () => [route.name, route.params.accountId, route.params.ruleId],
  ([name, , id]) =>
    [SOCIAL_ROUTES.NEW_STORY_RULE, SOCIAL_ROUTES.EDIT_STORY_RULE].includes(
      name
    ) && load(id),
  { immediate: true }
);
</script>

<template>
  <CrmPageLayout
    :title="
      route.params.ruleId
        ? t('SOCIAL_STORIES.RULE_FORM.EDIT_TITLE')
        : t('SOCIAL_STORIES.RULE_FORM.TITLE')
    "
    :description="t('SOCIAL_STORIES.RULE_FORM.DESCRIPTION')"
    :back-url="backTo"
    :back-label="t('SOCIAL_STORIES.TITLE')"
    stable-scrollbar
  >
    <ListingState
      v-if="isLoading || loadError"
      :is-loading="isLoading"
      :error="loadError"
      @retry="load(route.params.ruleId)"
    />
    <div
      v-else
      class="grid items-start gap-8 lg:grid-cols-[minmax(0,1fr)_20rem]"
    >
      <form class="flex flex-col min-w-0 gap-6" @submit.prevent="submit">
        <Input
          v-model="form.name"
          :label="t('SOCIAL_STORIES.RULE_FORM.NAME')"
          :placeholder="t('SOCIAL_STORIES.RULE_FORM.NAME_PLACEHOLDER')"
          :maxlength="NAME_MAX"
          required
          data-testid="rule-name"
        />
        <NetworkChoice
          v-model="form.inboxIds"
          :label="t('SOCIAL_STORIES.NETWORKS')"
          :connections="connections"
          @reconnected="reloadConnections"
        />

        <div class="flex flex-col gap-4">
          <RadioOptions
            v-model="form.source"
            :label="t('SOCIAL_STORIES.RULE_FORM.SOURCE.LABEL')"
            :options="sources"
          />
          <MediaPicker
            v-if="usesFile"
            v-model="form.files"
            v-model:uploading="isUploading"
            :max="1"
          />
          <Select
            v-else-if="collections.length"
            v-model="form.collectionId"
            :options="collectionOptions"
            :aria-label="t('SOCIAL_STORIES.RULE_FORM.COLLECTION')"
            :placeholder="t('SOCIAL_STORIES.RULE_FORM.CHOOSE_COLLECTION')"
            class="max-w-full [&>select]:max-w-full"
            data-testid="rule-collection"
          />
          <div v-else class="flex flex-col items-start gap-2">
            <p class="mb-0 text-sm text-n-slate-11">
              {{ t('SOCIAL_STORIES.RULE_FORM.NO_COLLECTIONS') }}
            </p>
            <Button
              type="button"
              size="sm"
              variant="faded"
              color="slate"
              icon="i-lucide-images"
              :label="t('SOCIAL_STORIES.RULE_FORM.OPEN_LIBRARY')"
              @click="router.push(accountScopedRoute(SOCIAL_ROUTES.LIBRARY))"
            />
          </div>
        </div>

        <StoryLook
          v-model:image-format="form.imageFormat"
          v-model:mentions="form.mentions"
          :has-photos="!usesFile || file?.kind === 'image'"
          :uses-instagram="usesInstagram"
        />
        <StoryTimes
          v-model:weekdays="form.weekdays"
          v-model:times="form.times"
          :timezone-name="timezoneName(timezone, resolvedLocale)"
        />

        <div class="flex items-start gap-3">
          <Switch
            v-model="form.active"
            class="mt-0.5"
            :aria-label="t('SOCIAL_STORIES.RULE_FORM.ACTIVE')"
            data-testid="rule-active"
          />
          <span class="flex flex-col min-w-0 gap-0.5">
            <span class="text-sm text-n-slate-12">
              {{ t('SOCIAL_STORIES.RULE_FORM.ACTIVE') }}
            </span>
            <span class="text-xs text-n-slate-11">
              {{ t('SOCIAL_STORIES.RULE_FORM.ACTIVE_HINT') }}
            </span>
          </span>
        </div>

        <p
          v-if="saveError"
          role="alert"
          class="p-3 mb-0 text-sm break-words rounded-xl bg-n-ruby-2 text-n-ruby-11"
        >
          {{ saveError }}
        </p>
        <Button
          type="submit"
          class="self-start"
          :label="t('SOCIAL_STORIES.RULE_FORM.SAVE')"
          :is-loading="isSaving"
          :disabled="isSaving || isUploading"
          data-testid="save-rule"
        />
      </form>

      <StoryPreview
        class="lg:sticky lg:top-0"
        :file="file"
        :image-format="form.imageFormat"
        :empty-text="emptyPreview"
      />
    </div>
    <LeaveGuard
      :is-dirty="isDirty || isUploading"
      :hint="t('SOCIAL_STORIES.LEAVE_HINT')"
    />
  </CrmPageLayout>
</template>
