<script setup>
// What the AI does with the reviews, for each business profile.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { aiProblemText } from '../../../googleBusiness/aiProblem';
import ProfileAiForm from './ProfileAiForm.vue';

const props = defineProps({
  settings: { type: Object, required: true },
});
const emit = defineEmits(['saved']);

const { t } = useI18n();
const problem = computed(() => aiProblemText(t, props.settings.ai_problem));
</script>

<template>
  <section
    class="flex flex-col min-w-0 gap-4 p-4 rounded-xl outline outline-1 -outline-offset-1 outline-n-weak"
    data-testid="google-business-ai"
  >
    <div class="flex flex-col min-w-0 gap-1">
      <h3 class="mb-0 break-words text-heading-2 text-n-slate-12">
        {{ t('GOOGLE_BUSINESS.AI.TITLE') }}
      </h3>
      <p class="mb-0 break-words text-body-main text-n-slate-11">
        {{ t('GOOGLE_BUSINESS.AI.DESCRIPTION') }}
      </p>
    </div>
    <p
      v-if="problem"
      role="status"
      class="px-4 py-3 mb-0 break-words rounded-xl bg-n-amber-3 text-n-amber-12 text-body-main"
      data-testid="google-business-ai-problem"
    >
      {{ problem }}
    </p>
    <ProfileAiForm
      v-for="profile in settings.profiles"
      :key="profile.id"
      :profile="profile"
      @saved="emit('saved', $event)"
    />
  </section>
</template>
