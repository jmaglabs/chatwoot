<script setup>
import { useI18n } from 'vue-i18n';
import { useLocale } from 'shared/composables/useLocale';

import NetworkName from './NetworkName.vue';
import PublicationPicture from './PublicationPicture.vue';
import StatusLabel from './StatusLabel.vue';
import { formatTime } from '../calendar';
import { headlineOf } from '../googlePost';
import { isStory } from '../stories/story';

const props = defineProps({
  publications: { type: Array, required: true },
  timezone: { type: String, required: true },
});
const emit = defineEmits(['open']);

const { t } = useI18n();
const { resolvedLocale } = useLocale();

const show = time => formatTime(time, resolvedLocale.value, props.timezone);
const publishedAt = targets =>
  Math.max(...targets.map(({ published_at: at }) => at || 0));
const timeOf = ({
  status,
  targets,
  scheduled_at: scheduledAt,
  updated_at: updatedAt,
}) => {
  if (status === 'publishing') return '';
  if (status === 'scheduled')
    return t('SOCIAL_MEDIA.PUBLICATION.GOES_OUT', { time: show(scheduledAt) });
  if (status === 'draft')
    return t('SOCIAL_MEDIA.PUBLICATION.CHANGED', { time: show(updatedAt) });
  if (status === 'published') return show(publishedAt(targets) || updatedAt);
  return show(scheduledAt || updatedAt);
};
const titleOf = publication =>
  isStory(publication)
    ? publication.story_rule?.name || t('SOCIAL_STORIES.STORY')
    : headlineOf(publication) || t('SOCIAL_MEDIA.POSTS.NO_CAPTION');
const problemOf = ({ targets }) =>
  targets.find(({ error }) => error)?.error.title;
</script>

<template>
  <ul class="flex flex-col p-0 m-0 list-none divide-y divide-n-weak">
    <li v-for="publication in publications" :key="publication.id" class="py-1">
      <button
        type="button"
        class="flex items-center w-full gap-3 p-2 rounded-xl text-start hover:bg-n-alpha-1"
        data-testid="publication"
        @click="emit('open', publication)"
      >
        <PublicationPicture
          :publication="publication"
          class="shrink-0 size-16"
        />
        <span class="flex flex-col flex-1 min-w-0 gap-1">
          <span class="text-sm break-words text-n-slate-12 line-clamp-2">
            {{ titleOf(publication) }}
          </span>
          <span
            class="flex flex-wrap items-center text-xs gap-x-3 gap-y-1 text-n-slate-11"
          >
            <StatusLabel
              :status="publication.status"
              :kind="publication.kind"
            />
            <NetworkName
              v-for="target in publication.targets"
              :key="target.id"
              :network="target.network"
            />
            <span v-if="timeOf(publication)">{{ timeOf(publication) }}</span>
          </span>
          <span
            v-if="problemOf(publication)"
            class="text-xs break-words text-n-ruby-11"
          >
            {{ problemOf(publication) }}
          </span>
        </span>
      </button>
    </li>
  </ul>
</template>
