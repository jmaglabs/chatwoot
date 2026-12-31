import { computed } from 'vue';
import { useI18n } from 'vue-i18n';
import { KNOWLEDGE_SUBJECTS, NO_SUBJECT } from '../helpers';

// The names of the Cérebro subjects.
export const useKnowledgeSubjects = () => {
  const { t } = useI18n();

  const names = computed(() => ({
    company: t('CRM_AI_KNOWLEDGE.SUBJECTS.COMPANY'),
    products: t('CRM_AI_KNOWLEDGE.SUBJECTS.PRODUCTS'),
    offer: t('CRM_AI_KNOWLEDGE.SUBJECTS.OFFER'),
    sales: t('CRM_AI_KNOWLEDGE.SUBJECTS.SALES'),
    policies: t('CRM_AI_KNOWLEDGE.SUBJECTS.POLICIES'),
    support: t('CRM_AI_KNOWLEDGE.SUBJECTS.SUPPORT'),
    marketing: t('CRM_AI_KNOWLEDGE.SUBJECTS.MARKETING'),
    numbers: t('CRM_AI_KNOWLEDGE.SUBJECTS.NUMBERS'),
    other: t('CRM_AI_KNOWLEDGE.SUBJECTS.OTHER'),
    [NO_SUBJECT]: t('CRM_AI_KNOWLEDGE.SUBJECTS.NONE'),
  }));
  const subjectName = key => names.value[key || NO_SUBJECT];

  // For a <select>: '' is the record without a subject.
  const options = computed(() => [
    { value: '', label: names.value[NO_SUBJECT] },
    ...KNOWLEDGE_SUBJECTS.map(value => ({ value, label: names.value[value] })),
  ]);

  return { subjectName, options };
};
