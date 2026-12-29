<script setup>
import { computed, watch, onMounted, ref, nextTick } from 'vue';
import { useI18n } from 'vue-i18n';
import {
  useMapGetter,
  useFunctionGetter,
  useStore,
} from 'dashboard/composables/store';
import { useAccount } from 'dashboard/composables/useAccount';
import { usePolicy } from 'dashboard/composables/usePolicy';
import { useUISettings } from 'dashboard/composables/useUISettings';
import { CRM_PERMISSIONS } from 'dashboard/constants/permissions';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useSessionVerification } from 'dashboard/composables/useSessionVerification';
import { useExternalContactLookup } from 'dashboard/composables/useExternalContactLookup';

import AccordionItem from 'dashboard/components/Accordion/AccordionItem.vue';
import ContactConversations from './ContactConversations.vue';
import ConversationAction from './ConversationAction.vue';
import ConversationRatings from './ConversationRatings.vue';
import ConversationParticipant from './ConversationParticipant.vue';
import ContactInfo from './contact/ContactInfo.vue';
import ContactLeadToggle from './contact/ContactLeadToggle.vue';
import ContactAiBlockToggle from './contact/ContactAiBlockToggle.vue';
import ContactBlacklistToggle from './contact/ContactBlacklistToggle.vue';
import ContactOptOutToggle from './contact/ContactOptOutToggle.vue';
import ContactMarksSummary from './contact/ContactMarksSummary.vue';
import ExternalLookupBadge from './contact/externalLookup/ExternalLookupBadge.vue';
import ExternalLookupSection from './contact/externalLookup/ExternalLookupSection.vue';
import UnverifiedVisitorBadge from 'dashboard/components-next/Conversation/UnverifiedVisitorBadge.vue';
import ContactNotes from './contact/ContactNotes.vue';
import ConversationReminders from './contact/ConversationReminders.vue';
import ConversationInfo from './ConversationInfo.vue';
import CustomAttributes from './customAttributes/CustomAttributes.vue';
import SharedFiles from './SharedFiles.vue';
import Draggable from 'vuedraggable';
import MacrosList from './Macros/List.vue';
import ShopifyOrdersList from 'dashboard/components/widgets/conversation/ShopifyOrdersList.vue';
import SidebarActionsHeader from 'dashboard/components-next/SidebarActionsHeader.vue';
import LinearIssuesList from 'dashboard/components/widgets/conversation/linear/IssuesList.vue';
import LinearSetupCTA from 'dashboard/components/widgets/conversation/linear/LinearSetupCTA.vue';
import StripeCustomer from 'dashboard/components/widgets/conversation/StripeCustomer.vue';
import ConversationFunnels from 'dashboard/routes/dashboard/crm/funnels/components/ConversationFunnels.vue';
import ConversationFollowups from 'dashboard/routes/dashboard/crm/followups/components/ConversationFollowups.vue';
import ConversationCases from 'dashboard/routes/dashboard/crm/components/ConversationCases.vue';
import ContactAiMemory from 'dashboard/routes/dashboard/crm/components/ContactAiMemory.vue';

const props = defineProps({
  conversationId: {
    type: [Number, String],
    required: true,
  },
  inboxId: {
    type: Number,
    default: undefined,
  },
});

const { t } = useI18n();
const currentRole = useMapGetter('getCurrentRole');
const canUseCrm = computed(() =>
  ['administrator', 'agent'].includes(currentRole.value)
);
const { can } = usePolicy();

const {
  uiSettings,
  updateUISettings,
  isContactSidebarItemOpen,
  conversationSidebarItemsOrder,
  toggleSidebarUIState,
  isOnExpandedLayout,
} = useUISettings();

const dragging = ref(false);
const conversationSidebarItems = ref([]);

const shopifyIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'shopify'
);

const isShopifyFeatureEnabled = computed(
  () => shopifyIntegration.value.enabled
);

const { isCloudFeatureEnabled, isModuleOn } = useAccount();

const isLinearFeatureEnabled = computed(() =>
  isCloudFeatureEnabled(FEATURE_FLAGS.LINEAR)
);

const linearIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'linear'
);

const isLinearClientIdConfigured = computed(() => {
  return !!linearIntegration.value?.id;
});

const isLinearConnected = computed(
  () => linearIntegration.value?.enabled || false
);

const store = useStore();
const stripeIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'stripe'
);
const currentChat = useMapGetter('getSelectedChat');
const { isUnverifiedSession } = useSessionVerification(currentChat);
const conversationId = computed(() => props.conversationId);
const conversationMetadataGetter = useMapGetter(
  'conversationMetadata/getConversationMetadata'
);
const currentConversationMetaData = computed(() =>
  conversationMetadataGetter.value(conversationId.value)
);
const conversationAdditionalAttributes = computed(
  () => currentConversationMetaData.value.additional_attributes || {}
);

const inboxGetter = useMapGetter('inboxes/getInbox');
const inbox = computed(() => {
  const inboxId = props.inboxId || currentChat.value.inbox_id;
  return (inboxId && inboxGetter.value(inboxId)) || {};
});

// The CRM section opens by default; the choice is remembered like the others.
// It can be dragged like the other sections (default position: first).
const isCrmSectionOpen = computed(
  () => uiSettings.value?.is_crm_section_open !== false
);
const toggleCrmSection = () => {
  updateUISettings({ is_crm_section_open: !isCrmSectionOpen.value });
};

// "Avaliações" (the scores of the AI) opens by default too.
const isRatingsSectionOpen = computed(
  () => uiSettings.value?.is_conversation_ratings_open !== false
);
const toggleRatingsSection = () => {
  updateUISettings({
    is_conversation_ratings_open: !isRatingsSectionOpen.value,
  });
};

const contactGetter = useMapGetter('contacts/getContact');
const contactId = computed(() => currentChat.value.meta?.sender?.id);
const contact = computed(() => contactGetter.value(contactId.value));
const contactAdditionalAttributes = computed(
  () => contact.value.additional_attributes || {}
);

// External contact lookup: badge under the phone and a fixed section before CRM.
const externalLookupIntegration = useFunctionGetter(
  'integrations/getIntegration',
  'external_contact_lookup'
);
const isExternalLookupEnabled = computed(
  () =>
    canUseCrm.value &&
    isModuleOn(FEATURE_FLAGS.EXTERNAL_CONTACT_LOOKUP) &&
    !!externalLookupIntegration.value?.enabled
);
const externalLookupContactKey = computed(() =>
  [
    contact.value.id,
    contact.value.phone_number,
    contact.value.email,
    contact.value.identifier,
  ].join('|')
);
const externalLookup = useExternalContactLookup({
  conversationId,
  enabled: isExternalLookupEnabled,
  contactKey: externalLookupContactKey,
});
const externalLookupSection = ref(null);
const isExternalLookupSectionOpen = computed(
  () => uiSettings.value?.is_external_lookup_section_open !== false
);
const toggleExternalLookupSection = () => {
  updateUISettings({
    is_external_lookup_section_open: !isExternalLookupSectionOpen.value,
  });
};
const openExternalLookupSection = async () => {
  if (!isExternalLookupSectionOpen.value) {
    updateUISettings({ is_external_lookup_section_open: true });
  }
  await nextTick();
  externalLookupSection.value?.scrollIntoView?.({
    behavior: 'smooth',
    block: 'nearest',
  });
};
const externalLookupTitle = computed(
  () =>
    externalLookup.systemName.value ||
    t('EXTERNAL_CONTACT_LOOKUP.PANEL.SECTION_FALLBACK')
);

const appliedContactFilter = useMapGetter('getAppliedContactFilter');

const isListScopedToContact = computed(
  () =>
    !isOnExpandedLayout.value &&
    appliedContactFilter.value?.id === contactId.value
);

const getContactDetails = () => {
  if (contactId.value) {
    store.dispatch('contacts/show', { id: contactId.value });
  }
};

watch(contactId, (newContactId, prevContactId) => {
  if (newContactId && newContactId !== prevContactId) {
    getContactDetails();
  }
});

const onDragEnd = () => {
  dragging.value = false;
  updateUISettings({
    conversation_sidebar_items_order: conversationSidebarItems.value,
  });
};

const closeContactPanel = () => {
  updateUISettings({
    is_contact_sidebar_open: false,
    is_copilot_panel_open: false,
  });
};

onMounted(() => {
  conversationSidebarItems.value = conversationSidebarItemsOrder.value;
  getContactDetails();
  store.dispatch('attributes/get', 0);
  store.dispatch('integrations/get');
});
</script>

<template>
  <div class="w-full">
    <SidebarActionsHeader
      :title="$t('CONVERSATION.SIDEBAR.CONTACT')"
      @close="closeContactPanel"
    />
    <ContactInfo :contact="contact" :inbox="inbox">
      <template v-if="isUnverifiedSession" #verification>
        <UnverifiedVisitorBadge align="end" />
      </template>
      <template v-if="isExternalLookupEnabled" #externalLookup>
        <ExternalLookupBadge
          :status="externalLookup.status.value"
          :system-name="externalLookup.systemName.value"
          @open="openExternalLookupSection"
        />
      </template>
    </ContactInfo>
    <div
      v-if="isExternalLookupEnabled"
      ref="externalLookupSection"
      class="px-2 pb-3"
      data-testid="contact-panel-external-lookup"
    >
      <AccordionItem
        :title="externalLookupTitle"
        :is-open="isExternalLookupSectionOpen"
        compact
        fixed
        @toggle="toggleExternalLookupSection"
      >
        <ExternalLookupSection
          :status="externalLookup.status.value"
          :result="externalLookup.result.value"
          :error-code="externalLookup.errorCode.value"
          :system-name="externalLookup.systemName.value"
          :is-pending="externalLookup.isPending.value"
          @refresh="externalLookup.refresh"
        />
      </AccordionItem>
    </div>
    <div class="px-2 pb-8 list-group">
      <Draggable
        :list="conversationSidebarItems"
        animation="200"
        ghost-class="ghost"
        handle=".drag-handle"
        item-key="name"
        class="flex flex-col gap-3"
        @start="dragging = true"
        @end="onDragEnd"
      >
        <template #item="{ element }">
          <div
            v-if="element.name === 'crm' && canUseCrm"
            data-testid="contact-panel-crm"
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CRM')"
              :is-open="isCrmSectionOpen"
              compact
              @toggle="toggleCrmSection"
            >
              <div class="flex flex-col divide-y divide-n-weak">
                <ConversationFunnels
                  v-if="
                    isModuleOn(FEATURE_FLAGS.CRM_FUNNELS) &&
                    can(CRM_PERMISSIONS)
                  "
                  :conversation-id="conversationId"
                  class="p-3"
                />
                <ConversationCases
                  v-if="isModuleOn(FEATURE_FLAGS.SUPPORT_CASES)"
                  :conversation-id="conversationId"
                  class="p-3"
                />
                <ConversationFollowups
                  v-if="isModuleOn(FEATURE_FLAGS.CRM_FOLLOWUPS)"
                  :conversation-id="conversationId"
                  class="p-3"
                />
                <ContactAiMemory
                  v-if="contactId && isModuleOn(FEATURE_FLAGS.AI_AGENTS)"
                  :contact-id="contactId"
                  class="p-3"
                />
              </div>
            </AccordionItem>
          </div>
          <div
            v-else-if="element.name === 'contact_marks' && contact.id"
            data-testid="contact-marks-section"
          >
            <AccordionItem
              :title="$t('CONTACT_PANEL.MARKS')"
              :is-open="isContactSidebarItemOpen('is_contact_marks_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_contact_marks_open', value)
              "
            >
              <template
                v-if="!isContactSidebarItemOpen('is_contact_marks_open')"
                #button
              >
                <ContactMarksSummary
                  :contact-id="contact.id"
                  :show-lead="isModuleOn(FEATURE_FLAGS.CRM_LEADS)"
                />
              </template>
              <div
                class="flex flex-col overflow-hidden divide-y rounded-b-lg divide-n-weak"
              >
                <ContactLeadToggle
                  v-if="isModuleOn(FEATURE_FLAGS.CRM_LEADS)"
                  :contact-id="contact.id"
                />
                <ContactOptOutToggle :contact-id="contact.id" />
                <ContactAiBlockToggle :contact-id="contact.id" />
                <ContactBlacklistToggle :contact-id="contact.id" />
              </div>
            </AccordionItem>
          </div>
          <div
            v-else-if="element.name === 'conversation_actions'"
            class="conversation--actions"
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_ACTIONS')"
              :is-open="isContactSidebarItemOpen('is_conv_actions_open')"
              @toggle="
                value => toggleSidebarUIState('is_conv_actions_open', value)
              "
            >
              <ConversationAction
                :conversation-id="conversationId"
                :inbox-id="inboxId"
              />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'conversation_ratings' &&
              isModuleOn(FEATURE_FLAGS.AI_AGENTS)
            "
            data-testid="contact-panel-ratings"
          >
            <AccordionItem
              :title="$t('ACTIVITY_LOG.PANEL.TITLE')"
              :is-open="isRatingsSectionOpen"
              compact
              @toggle="toggleRatingsSection"
            >
              <ConversationRatings :conversation-id="conversationId" />
            </AccordionItem>
          </div>
          <div
            v-else-if="element.name === 'conversation_participants'"
            class="conversation--actions"
          >
            <AccordionItem
              :title="$t('CONVERSATION_PARTICIPANTS.SIDEBAR_TITLE')"
              :is-open="isContactSidebarItemOpen('is_conv_participants_open')"
              @toggle="
                value =>
                  toggleSidebarUIState('is_conv_participants_open', value)
              "
            >
              <ConversationParticipant
                :conversation-id="conversationId"
                :inbox-id="inboxId"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'conversation_info'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_INFO')"
              :is-open="isContactSidebarItemOpen('is_conv_details_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_conv_details_open', value)
              "
            >
              <ConversationInfo
                :conversation-attributes="conversationAdditionalAttributes"
                :contact-attributes="contactAdditionalAttributes"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'contact_attributes'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONTACT_ATTRIBUTES')"
              :is-open="isContactSidebarItemOpen('is_contact_attributes_open')"
              compact
              @toggle="
                value =>
                  toggleSidebarUIState('is_contact_attributes_open', value)
              "
            >
              <CustomAttributes
                attribute-type="contact_attribute"
                attribute-from="conversation_contact_panel"
                :contact-id="contact.id"
              />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'previous_conversation' && !isListScopedToContact
            "
          >
            <AccordionItem
              v-if="contact.id"
              :title="
                $t('CONVERSATION_SIDEBAR.ACCORDION.PREVIOUS_CONVERSATION')
              "
              :is-open="isContactSidebarItemOpen('is_previous_conv_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_previous_conv_open', value)
              "
            >
              <ContactConversations
                :contact-id="contact.id"
                :conversation-id="conversationId"
              />
            </AccordionItem>
          </div>
          <woot-feature-toggle
            v-else-if="element.name === 'macros'"
            feature-key="macros"
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.MACROS')"
              :is-open="isContactSidebarItemOpen('is_macro_open')"
              compact
              @toggle="value => toggleSidebarUIState('is_macro_open', value)"
            >
              <MacrosList :conversation-id="conversationId" />
            </AccordionItem>
          </woot-feature-toggle>
          <div
            v-else-if="
              element.name === 'linear_issues' &&
              isLinearFeatureEnabled &&
              isLinearClientIdConfigured
            "
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.LINEAR_ISSUES')"
              :is-open="isContactSidebarItemOpen('is_linear_issues_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_linear_issues_open', value)
              "
            >
              <LinearSetupCTA v-if="!isLinearConnected" />
              <LinearIssuesList v-else :conversation-id="conversationId" />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'shopify_orders' && isShopifyFeatureEnabled
            "
          >
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHOPIFY_ORDERS')"
              :is-open="isContactSidebarItemOpen('is_shopify_orders_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_shopify_orders_open', value)
              "
            >
              <ShopifyOrdersList :contact-id="contactId" />
            </AccordionItem>
          </div>
          <div
            v-else-if="
              element.name === 'stripe_customer' &&
              isCloudFeatureEnabled(FEATURE_FLAGS.STRIPE) &&
              stripeIntegration.enabled
            "
          >
            <AccordionItem
              :title="$t('STRIPE_INTEGRATION.TITLE')"
              :is-open="isContactSidebarItemOpen('is_stripe_customer_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_stripe_customer_open', value)
              "
            >
              <StripeCustomer
                v-if="isContactSidebarItemOpen('is_stripe_customer_open')"
                :conversation-id="conversationId"
                :contact-email="contact.email"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'contact_notes'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.CONTACT_NOTES')"
              :is-open="isContactSidebarItemOpen('is_contact_notes_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_contact_notes_open', value)
              "
            >
              <ContactNotes :contact-id="contactId" />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'conversation_reminders'">
            <AccordionItem
              :title="
                $t('CONVERSATION_SIDEBAR.ACCORDION.CONVERSATION_REMINDERS')
              "
              :is-open="
                isContactSidebarItemOpen('is_conversation_reminders_open')
              "
              compact
              @toggle="
                value =>
                  toggleSidebarUIState('is_conversation_reminders_open', value)
              "
            >
              <ConversationReminders
                :conversation-id="conversationId"
                :inbox-id="inboxId"
              />
            </AccordionItem>
          </div>
          <div v-else-if="element.name === 'shared_files'">
            <AccordionItem
              :title="$t('CONVERSATION_SIDEBAR.ACCORDION.SHARED_FILES')"
              :is-open="isContactSidebarItemOpen('is_shared_files_open')"
              compact
              @toggle="
                value => toggleSidebarUIState('is_shared_files_open', value)
              "
            >
              <SharedFiles />
            </AccordionItem>
          </div>
        </template>
      </Draggable>
    </div>
  </div>
</template>

<style lang="scss" scoped>
:deep(.contact--profile) {
  @apply pb-3 border-b border-solid border-n-weak;
}
</style>
