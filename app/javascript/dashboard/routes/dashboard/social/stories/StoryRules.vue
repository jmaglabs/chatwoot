<script setup>
// The automatic stories: turn on and off, see when the next one goes out and
// what each time gave.
import { computed, ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useRouter } from 'vue-router';
import { useAlert } from 'dashboard/composables';
import { useAccount } from 'dashboard/composables/useAccount';
import { useLocale } from 'shared/composables/useLocale';
import SocialStoryRulesAPI from 'dashboard/api/socialStoryRules';

import Button from 'dashboard/components-next/button/Button.vue';
import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import Switch from 'dashboard/components-next/switch/Switch.vue';
import CrmEmptyState from '../../crm/components/CrmEmptyState.vue';
import { errorText } from '../../instagramComments/errors';
import MediaPreview from '../components/MediaPreview.vue';
import NetworkName from '../components/NetworkName.vue';
import StoryRuleHistory from './StoryRuleHistory.vue';
import { formatTime, weekdayNames } from '../calendar';
import { SOCIAL_ROUTES } from '../social.routes';

const props = defineProps({
  inboxId: { type: Number, default: undefined },
  timezone: { type: String, required: true },
});

const { t } = useI18n();
const router = useRouter();
const { accountScopedRoute } = useAccount();
const { resolvedLocale } = useLocale();

const rules = ref([]);
const isLoading = ref(true);
const loadError = ref('');
const busyId = ref(null);
const deleting = ref(null);
const deleteDialog = ref(null);
const history = ref(null);

const shown = computed(() =>
  props.inboxId
    ? rules.value.filter(({ inboxes }) =>
        inboxes.some(({ id }) => id === props.inboxId)
      )
    : rules.value
);

const load = async () => {
  isLoading.value = true;
  loadError.value = '';
  try {
    const { data } = await SocialStoryRulesAPI.get();
    rules.value = data.payload;
  } catch {
    loadError.value = t('SOCIAL_STORIES.RULES.LOAD_ERROR');
  }
  isLoading.value = false;
};
load();

const time = at => formatTime(at, resolvedLocale.value, props.timezone);
const daysOf = ({ weekdays }) => {
  if (weekdays.length === 7) return t('SOCIAL_STORIES.RULES.EVERY_DAY');
  const names = weekdayNames(resolvedLocale.value, 'short');
  return weekdays.map(day => names[day]).join(', ');
};
const sourceOf = ({ file, collection }) => {
  if (file) return file.name;
  if (!collection) return t('SOCIAL_STORIES.RULES.NO_SOURCE');
  const { name, files_count: count } = collection;
  return t('SOCIAL_STORIES.RULES.FROM_COLLECTION', { name, count }, count);
};

const act = async (rule, request, done) => {
  busyId.value = rule.id;
  try {
    done(await request());
  } catch (error) {
    useAlert(errorText(error, t('SOCIAL_STORIES.RULES.ERROR')));
  } finally {
    busyId.value = null;
  }
};
const turn = (rule, active) =>
  act(
    rule,
    () => SocialStoryRulesAPI.update(rule.id, { active }),
    ({ data }) => {
      Object.assign(rule, data.payload);
      useAlert(
        active
          ? t('SOCIAL_STORIES.RULES.TURNED_ON', { time: time(rule.next_at) })
          : t('SOCIAL_STORIES.RULES.TURNED_OFF')
      );
    }
  );
const askDelete = rule => {
  deleting.value = rule;
  deleteDialog.value.open();
};
const destroy = () =>
  act(
    deleting.value,
    () => SocialStoryRulesAPI.delete(deleting.value.id),
    () => {
      rules.value = rules.value.filter(({ id }) => id !== deleting.value.id);
      deleteDialog.value.close();
      useAlert(t('SOCIAL_STORIES.RULES.DELETED'));
    }
  );
const edit = ({ id }) =>
  router.push(
    accountScopedRoute(SOCIAL_ROUTES.EDIT_STORY_RULE, { ruleId: id })
  );
</script>

<template>
  <ListingState
    v-if="isLoading || loadError"
    :is-loading="isLoading"
    :error="loadError"
    @retry="load"
  />
  <CrmEmptyState
    v-else-if="!rules.length"
    icon="i-lucide-repeat"
    :title="t('SOCIAL_STORIES.RULES.EMPTY.TITLE')"
    :hint="t('SOCIAL_STORIES.RULES.EMPTY.HINT')"
  />
  <p
    v-else-if="!shown.length"
    class="py-10 mb-0 text-sm text-center text-n-slate-11"
  >
    {{ t('SOCIAL_STORIES.RULES.EMPTY.SEARCH') }}
  </p>
  <ul v-else class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
    <li
      v-for="rule in shown"
      :key="rule.id"
      class="flex flex-wrap items-start gap-3 py-4"
      data-testid="story-rule"
    >
      <MediaPreview
        v-if="rule.file"
        :file="rule.file"
        class="w-12 h-20 rounded-lg shrink-0"
      />
      <span
        v-else
        class="flex items-center justify-center w-12 h-20 rounded-lg shrink-0 bg-n-alpha-2 text-n-slate-11"
      >
        <span class="i-lucide-images size-5" />
      </span>
      <div class="flex flex-col flex-1 min-w-0 gap-1 text-sm basis-40">
        <span class="font-medium break-words text-n-slate-12">
          {{ rule.name }}
        </span>
        <span class="break-words text-n-slate-11">{{ sourceOf(rule) }}</span>
        <span class="break-words text-n-slate-11">
          {{ `${daysOf(rule)} · ${rule.times.join(', ')}` }}
        </span>
        <span
          class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
        >
          <NetworkName
            v-for="inbox in rule.inboxes"
            :key="inbox.id"
            :network="inbox.network"
          />
          <span v-if="!rule.inboxes.length">
            {{ t('SOCIAL_STORIES.RULES.NO_NETWORK') }}
          </span>
          <span data-testid="next-story">
            {{
              rule.next_at
                ? t('SOCIAL_STORIES.RULES.NEXT', { time: time(rule.next_at) })
                : t('SOCIAL_STORIES.RULES.OFF')
            }}
          </span>
        </span>
      </div>
      <div class="flex items-center gap-1 ms-auto">
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-history"
          :aria-label="t('SOCIAL_STORIES.RULES.HISTORY')"
          :title="t('SOCIAL_STORIES.RULES.HISTORY')"
          data-testid="rule-history"
          @click="history.open(rule)"
        />
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="slate"
          icon="i-lucide-pencil"
          :aria-label="t('SOCIAL_STORIES.RULES.EDIT')"
          :title="t('SOCIAL_STORIES.RULES.EDIT')"
          data-testid="edit-rule"
          @click="edit(rule)"
        />
        <Button
          type="button"
          size="sm"
          variant="ghost"
          color="ruby"
          icon="i-lucide-trash-2"
          :aria-label="t('SOCIAL_STORIES.RULES.DELETE')"
          :title="t('SOCIAL_STORIES.RULES.DELETE')"
          data-testid="delete-rule"
          @click="askDelete(rule)"
        />
        <Switch
          class="ms-2"
          :model-value="rule.active"
          :disabled="busyId === rule.id"
          :aria-label="t('SOCIAL_STORIES.RULES.TURN', { name: rule.name })"
          data-testid="turn-rule"
          @update:model-value="turn(rule, $event)"
        />
      </div>
    </li>
  </ul>

  <StoryRuleHistory ref="history" :timezone="timezone" />
  <Dialog
    ref="deleteDialog"
    type="alert"
    width="md"
    :title="
      t('SOCIAL_STORIES.RULES.DELETE_TITLE', { name: deleting?.name || '' })
    "
    :description="t('SOCIAL_STORIES.RULES.DELETE_HINT')"
    :confirm-button-label="t('SOCIAL_STORIES.RULES.DELETE')"
    :is-loading="Boolean(busyId)"
    @confirm="destroy"
  />
</template>
