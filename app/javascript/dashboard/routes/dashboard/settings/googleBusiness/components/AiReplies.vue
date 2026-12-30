<script setup>
// What the AI does with the reviews of a business profile.
import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { aiProblemText } from '../../../googleBusiness/aiProblem';
import Notice from './Notice.vue';
import ProfileAiForm from './ProfileAiForm.vue';
import Section from './Section.vue';

const props = defineProps({
  profile: { type: Object, required: true },
  aiProblem: { type: String, default: null },
});
const emit = defineEmits(['saved']);

const { t } = useI18n();
const problem = computed(() => aiProblemText(t, props.aiProblem));
</script>

<template>
  <Section
    :title="t('GOOGLE_BUSINESS.AI.TITLE')"
    :description="t('GOOGLE_BUSINESS.AI.DESCRIPTION')"
    data-testid="google-business-ai"
  >
    <Notice v-if="problem" data-testid="google-business-ai-problem">
      {{ problem }}
    </Notice>
    <ProfileAiForm :profile="profile" @saved="emit('saved', $event)" />
  </Section>
</template>
