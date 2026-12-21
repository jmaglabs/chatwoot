<script setup>
import { useI18n } from 'vue-i18n';
import { REACTION_SIDES } from './constants';

defineProps({
  // [{ side, emoji, user }], at most one of the customer and one of the company.
  reactions: { type: Array, required: true },
  // The team can change its reaction by clicking on it.
  canReact: { type: Boolean, default: false },
});

const emit = defineEmits(['open']);

const { t } = useI18n();

const author = ({ side, user }) => {
  if (side === REACTION_SIDES.CUSTOMER)
    return t('CONVERSATION.REACTIONS.BY_CUSTOMER');

  return user
    ? t('CONVERSATION.REACTIONS.BY_USER', { name: user.name })
    : t('CONVERSATION.REACTIONS.BY_COMPANY');
};
const isOurs = ({ side }) => side === REACTION_SIDES.BUSINESS;
const change = reaction =>
  t('CONVERSATION.REACTIONS.CHANGE', { who: author(reaction) });
</script>

<template>
  <div
    data-test-id="reaction-chips"
    class="flex items-center h-6 gap-0.5 px-1 text-sm leading-none border rounded-full bg-n-surface-1 border-n-weak shadow-sm"
  >
    <template v-for="reaction in reactions" :key="reaction.side">
      <button
        v-if="canReact && isOurs(reaction)"
        v-tooltip.top="change(reaction)"
        type="button"
        data-test-id="reaction-business"
        class="flex items-center justify-center !p-0 rounded-full h-5 min-w-5 focus-visible:outline focus-visible:outline-2 focus-visible:outline-n-brand"
        :aria-label="`${reaction.emoji} ${change(reaction)}`"
        @click.stop="emit('open', $event)"
      >
        {{ reaction.emoji }}
      </button>
      <span
        v-else
        v-tooltip.top="author(reaction)"
        role="img"
        :data-test-id="`reaction-${reaction.side}`"
        class="flex items-center justify-center h-5 min-w-5"
        :aria-label="`${reaction.emoji} ${author(reaction)}`"
      >
        {{ reaction.emoji }}
      </span>
    </template>
  </div>
</template>
