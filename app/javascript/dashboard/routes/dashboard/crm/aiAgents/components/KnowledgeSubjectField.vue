<script setup>
import { useId } from 'vue';
import { useI18n } from 'vue-i18n';
import Select from 'dashboard/components-next/select/Select.vue';
import { useKnowledgeSubjects } from '../composables/useKnowledgeSubjects';

// The subject in the form of an article or of a fact. '' is no subject.
const subject = defineModel({ type: String, default: '' });

const { t } = useI18n();
const { options } = useKnowledgeSubjects();
const id = useId();
</script>

<template>
  <div class="flex flex-col gap-1">
    <label :for="id" class="mb-0 text-heading-3 text-n-slate-12">
      {{ t('CRM_AI_KNOWLEDGE.SUBJECT') }}
    </label>
    <Select
      :id="id"
      v-model="subject"
      :options="options"
      class="max-w-full"
      data-testid="knowledge-form-subject"
    />
  </div>
</template>
