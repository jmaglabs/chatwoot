<script setup>
// What each time of an automatic story gave, the newest first.
import { ref } from 'vue';
import { useI18n } from 'vue-i18n';
import { useAbortableRequest } from 'dashboard/composables/useAbortableRequest';
import { useLocale } from 'shared/composables/useLocale';
import SocialStoryRulesAPI from 'dashboard/api/socialStoryRules';

import Dialog from 'dashboard/components-next/dialog/Dialog.vue';
import ListingState from 'dashboard/components-next/listing/ListingState.vue';
import NetworkName from '../components/NetworkName.vue';
import PublicationPicture from '../components/PublicationPicture.vue';
import StatusLabel from '../components/StatusLabel.vue';
import { formatTime } from '../calendar';
import { linkOf } from './story';

defineProps({
  timezone: { type: String, required: true },
});

const { t } = useI18n();
const { resolvedLocale } = useLocale();
const { run, isPending } = useAbortableRequest();

const dialog = ref(null);
const rule = ref(null);
const slots = ref([]);
const loadError = ref('');

const load = async () => {
  slots.value = [];
  loadError.value = '';
  try {
    const response = await run(signal =>
      SocialStoryRulesAPI.history(rule.value.id, { signal })
    );
    if (response) slots.value = response.data.payload;
  } catch {
    loadError.value = t('SOCIAL_STORIES.HISTORY.ERROR');
  }
};
const open = chosen => {
  rule.value = chosen;
  dialog.value.open();
  load();
};

defineExpose({ open });
</script>

<template>
  <Dialog
    ref="dialog"
    width="lg"
    overflow-y-auto
    :title="t('SOCIAL_STORIES.HISTORY.TITLE', { name: rule?.name || '' })"
    :show-confirm-button="false"
    :cancel-button-label="t('SOCIAL_STORIES.HISTORY.CLOSE')"
  >
    <ListingState
      v-if="isPending || loadError || !slots.length"
      :is-loading="isPending"
      :error="loadError"
      :message="t('SOCIAL_STORIES.HISTORY.EMPTY')"
      @retry="load"
    />
    <ul
      v-else
      class="flex flex-col p-0 m-0 overflow-y-auto list-none divide-y divide-n-weak max-h-[60vh]"
    >
      <li
        v-for="{ id, runs_at: runsAt, error, hidden, publication } in slots"
        :key="id"
        class="flex items-start gap-3 py-3 text-sm"
        data-testid="story-slot"
      >
        <PublicationPicture
          v-if="publication"
          :publication="publication"
          class="w-9 h-16 shrink-0"
        />
        <div class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="text-n-slate-12">
            {{ formatTime(runsAt, resolvedLocale, timezone) }}
          </span>
          <template v-if="publication">
            <span
              v-for="target in publication.targets"
              :key="target.id"
              class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
            >
              <NetworkName :network="target.network" />
              <StatusLabel :status="target.status" kind="story" />
              <a
                v-if="linkOf(target)"
                :href="linkOf(target)"
                target="_blank"
                rel="noopener noreferrer"
                class="text-n-blue-11"
              >
                {{ t('SOCIAL_STORIES.HISTORY.SEE') }}
              </a>
              <span v-if="target.error" class="break-words text-n-ruby-11">
                {{ target.error.title }}
              </span>
            </span>
          </template>
          <span v-else class="text-xs break-words text-n-slate-11">
            <template v-if="error">
              {{ `${t('SOCIAL_STORIES.HISTORY.NOTHING_SENT')}: ${error}` }}
            </template>
            <template v-else>
              {{
                hidden
                  ? t('SOCIAL_STORIES.HISTORY.HIDDEN')
                  : t('SOCIAL_STORIES.HISTORY.DELETED')
              }}
            </template>
          </span>
        </div>
      </li>
    </ul>
  </Dialog>
</template>
