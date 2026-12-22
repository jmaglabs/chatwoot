<script>
import { mapGetters } from 'vuex';
import { FEATURE_FLAGS } from 'dashboard/featureFlags';
import { useAlert } from 'dashboard/composables';
import {
  DuplicateContactException,
  ExceptionWithMessage,
} from 'shared/helpers/CustomErrors';
import { useExactTimestamp } from 'shared/composables/useExactTimestamp';
import { usePolicy } from 'dashboard/composables/usePolicy';
import ContactInfoRow from './ContactInfoRow.vue';
import ViewAllConversations from './ViewAllConversations.vue';
import Avatar from 'next/avatar/Avatar.vue';
import SocialProfileLinks from 'dashboard/components-next/social-profiles/SocialProfileLinks.vue';
import EditContact from './EditContact.vue';
import ContactMergeModal from 'dashboard/modules/contact/ContactMergeModal.vue';
import ContactDeleteModal from 'dashboard/modules/contact/ContactDeleteModal.vue';
import ComposeConversation from 'dashboard/components-next/NewConversation/ComposeConversation.vue';
import NextButton from 'dashboard/components-next/button/Button.vue';
import InlineInput from 'dashboard/components-next/inline-input/InlineInput.vue';
import Flag from 'dashboard/components-next/flag/Flag.vue';
import ChannelIcon from 'dashboard/components-next/icon/ChannelIcon.vue';
import ContactOtherNames from 'dashboard/components-next/Contacts/ContactNames/ContactOtherNames.vue';

export default {
  components: {
    ContactOtherNames,
    NextButton,
    ContactInfoRow,
    ViewAllConversations,
    EditContact,
    Avatar,
    ComposeConversation,
    SocialProfileLinks,
    ContactMergeModal,
    ContactDeleteModal,
    InlineInput,
    Flag,
    ChannelIcon,
  },
  props: {
    contact: {
      type: Object,
      default: () => ({}),
    },
    showAvatar: {
      type: Boolean,
      default: true,
    },
    // Inbox of the conversation, shown under the name as the channel.
    inbox: {
      type: Object,
      default: () => ({}),
    },
  },
  emits: ['panelClose'],
  setup() {
    const { can } = usePolicy();
    return {
      can,
      exactTimestamp: useExactTimestamp(),
    };
  },
  data() {
    return {
      showEditModal: false,
      isEditingName: false,
      editName: '',
      addingField: '',
      showMoreActions: false,
    };
  },
  computed: {
    canEdit() {
      return this.can('contact_edit');
    },
    ...mapGetters({
      uiFlags: 'contacts/getUIFlags',
      isFeatureEnabledOnAccount: 'accounts/isFeatureEnabledonAccount',
    }),
    hasCompaniesFeature() {
      return this.isFeatureEnabledOnAccount(
        Number(this.$route.params.accountId),
        FEATURE_FLAGS.COMPANIES
      );
    },
    contactProfileLink() {
      return `/app/accounts/${this.$route.params.accountId}/contacts/${this.contact.id}`;
    },
    companyLink() {
      return this.hasCompaniesFeature &&
        this.can('contact_view') &&
        this.contact.company_id
        ? `/app/accounts/${this.$route.params.accountId}/companies/${this.contact.company_id}`
        : '';
    },
    // A name made only of digits and symbols (a phone number) makes a poor
    // avatar: show the default figure instead of a "+".
    avatarName() {
      const name = this.contact.name || '';
      return /\p{L}/u.test(name) ? name : '';
    },
    // Empty fields become small "Add …" links instead of "Not available" rows.
    missingFields() {
      if (!this.canEdit) return [];
      const fields = [];
      if (!this.contact.email) {
        fields.push({
          key: 'email',
          label: this.$t('CONTACT_PANEL.ADD_EMAIL'),
        });
      }
      if (!this.contact.phone_number) {
        fields.push({
          key: 'phone_number',
          label: this.$t('CONTACT_PANEL.ADD_PHONE'),
        });
      }
      if (
        !this.additionalAttributes.company_name &&
        !this.hasCompaniesFeature
      ) {
        fields.push({
          key: 'company_name',
          label: this.$t('CONTACT_PANEL.ADD_COMPANY'),
        });
      }
      return fields;
    },
    additionalAttributes() {
      return this.contact.additional_attributes || {};
    },
    location() {
      const { country = '', city = '' } = this.additionalAttributes;
      const cityAndCountry = [city, country].filter(item => !!item).join(', ');

      if (!cityAndCountry) {
        return '';
      }
      return this.countryCode ? cityAndCountry : `${cityAndCountry} 🌎`;
    },
    countryCode() {
      const { country_code: countryCode } = this.additionalAttributes;
      const isValid =
        typeof countryCode === 'string' && /^[a-z]{2}$/i.test(countryCode);
      return isValid ? countryCode : '';
    },
    socialProfiles() {
      const {
        social_profiles: socialProfiles,
        screen_name: twitterScreenName,
        social_telegram_user_name: telegramUsername,
      } = this.additionalAttributes;

      const telegram = socialProfiles?.telegram || telegramUsername || '';
      const twitter = socialProfiles?.twitter || twitterScreenName || '';

      return {
        ...(socialProfiles || {}),
        twitter,
        telegram,
      };
    },
    whatsappUsername() {
      const username =
        this.socialProfiles.whatsapp ||
        this.additionalAttributes.social_whatsapp_user_name ||
        '';

      return username.toString().replace(/^@+/, '');
    },
    formattedWhatsappUsername() {
      return this.whatsappUsername ? `@${this.whatsappUsername}` : '';
    },
  },
  watch: {
    'contact.id': {
      handler(id) {
        this.addingField = '';
        this.showMoreActions = false;
        this.$store.dispatch('contacts/fetchContactableInbox', id);
      },
      immediate: true,
    },
  },
  methods: {
    isFieldShown(key, value) {
      return !!value || this.addingField === key;
    },
    startAdding(key) {
      this.addingField = key;
      this.$nextTick(() => {
        this.$refs[`row-${key}`]?.startEditing();
      });
    },
    stopAdding() {
      this.addingField = '';
    },
    toggleEditModal() {
      this.showEditModal = !this.showEditModal;
    },
    startEditingName() {
      if (!this.canEdit) return;
      this.editName = this.contact.name || '';
      this.isEditingName = true;
      this.$nextTick(() => {
        this.$refs.nameInput?.focus();
      });
    },
    saveNameEdit() {
      if (!this.isEditingName) return;
      this.isEditingName = false;
      const trimmed = this.editName.trim();
      if (trimmed && trimmed !== this.contact.name) {
        this.updateContactField({ name: trimmed });
      }
    },
    cancelNameEdit() {
      this.isEditingName = false;
    },
    onFieldUpdate(field, value) {
      this.updateContactField({ [field]: value });
    },
    async updateContactField(attrs) {
      const contactId = this.contact.id;
      try {
        await this.$store.dispatch('contacts/update', {
          id: contactId,
          ...attrs,
        });
        useAlert(this.$t('CONTACT_FORM.SUCCESS_MESSAGE'));
        await this.$store.dispatch('contacts/fetchContactableInbox', contactId);
      } catch (error) {
        if (error instanceof DuplicateContactException) {
          const detail = error.contactErrorDetail;
          if (detail) {
            useAlert(detail);
          } else {
            const invalidAttrs = Array.isArray(error.data) ? error.data : [];
            if (invalidAttrs.includes('email')) {
              useAlert(this.$t('CONTACT_FORM.FORM.EMAIL_ADDRESS.DUPLICATE'));
            } else if (invalidAttrs.includes('phone_number')) {
              useAlert(this.$t('CONTACT_FORM.FORM.PHONE_NUMBER.DUPLICATE'));
            } else {
              useAlert(this.$t('CONTACT_FORM.ERROR_MESSAGE'));
            }
          }
        } else if (error instanceof ExceptionWithMessage) {
          useAlert(error.data);
        } else {
          useAlert(error.message || this.$t('CONTACT_FORM.ERROR_MESSAGE'));
        }
      }
    },
  },
};
</script>

<template>
  <div class="relative items-center w-full px-4 pt-4 pb-3">
    <div class="flex flex-col w-full gap-3 text-left rtl:text-right">
      <div class="flex items-start w-full min-w-0 gap-3">
        <Avatar
          v-if="showAvatar"
          :src="contact.thumbnail"
          :name="avatarName"
          :status="contact.availability_status"
          :size="40"
          hide-offline-status
          class="flex-shrink-0"
        />
        <div class="flex flex-col flex-1 min-w-0 gap-0.5">
          <div
            v-if="showAvatar"
            class="group/name flex items-center w-full min-w-0 gap-2"
          >
            <InlineInput
              v-if="isEditingName"
              ref="nameInput"
              v-model="editName"
              custom-input-class="!text-base !font-medium !w-auto max-w-full [field-sizing:content]"
              class="!w-fit min-w-0"
              @enter-press="saveNameEdit"
              @escape-press="cancelNameEdit"
              @blur="saveNameEdit"
            />
            <h3
              v-else
              class="min-w-0 my-0 text-base font-medium capitalize truncate text-n-slate-12"
              :class="{ 'cursor-pointer hover:text-n-slate-12/80': canEdit }"
              :title="
                canEdit ? $t('CONTACT_PANEL.CLICK_TO_EDIT') : contact.name
              "
              @click="startEditingName"
            >
              {{ contact.name }}
            </h3>
            <slot name="verification" />
            <span
              v-if="contact.created_at"
              v-tooltip.left="
                `${$t('CONTACT_PANEL.CREATED_AT_LABEL')} ${exactTimestamp(
                  contact.created_at
                )}`
              "
              class="i-lucide-info size-3.5 flex-shrink-0 text-n-slate-10"
            />
            <a
              v-if="can('contact_view')"
              :href="contactProfileLink"
              target="_blank"
              rel="noopener nofollow noreferrer"
              class="flex flex-shrink-0"
            >
              <span class="i-lucide-external-link size-3.5 text-n-slate-10" />
            </a>
            <NextButton
              v-if="canEdit"
              ghost
              xs
              slate
              icon="i-lucide-pencil"
              :title="$t('CONTACT_PANEL.CLICK_TO_EDIT')"
              class="flex-shrink-0 -ms-1 opacity-0 transition-opacity"
              :class="
                isEditingName
                  ? 'invisible'
                  : 'group-hover/name:opacity-100 focus-visible:opacity-100'
              "
              @click="startEditingName"
            />
          </div>
          <ContactOtherNames
            v-if="showAvatar"
            :contact="contact"
            with-internal
            class="mb-0.5"
          />
          <p
            v-if="inbox && inbox.id"
            :title="inbox.name"
            class="flex items-center min-w-0 gap-1 mb-0 text-xs text-n-slate-10"
            data-testid="contact-channel"
          >
            <span class="flex-shrink-0">{{ $t('CONTACT_PANEL.VIA') }}</span>
            <ChannelIcon :inbox="inbox" class="flex-shrink-0 size-3.5" />
            <span class="min-w-0 break-words">{{ inbox.name }}</span>
          </p>
        </div>
      </div>

      <p v-if="additionalAttributes.description" class="break-words mb-0">
        {{ additionalAttributes.description }}
      </p>
      <div class="flex flex-col items-start w-full gap-1">
        <ContactInfoRow
          v-if="isFieldShown('email', contact.email)"
          ref="row-email"
          :href="contact.email ? `mailto:${contact.email}` : ''"
          :value="contact.email"
          icon="i-lucide-mail"
          :title="$t('CONTACT_PANEL.EMAIL_ADDRESS')"
          show-copy
          :editable="canEdit"
          data-testid="contact-row-email"
          @update="value => onFieldUpdate('email', value)"
          @close="stopAdding"
        />
        <ContactInfoRow
          v-if="isFieldShown('phone_number', contact.phone_number)"
          ref="row-phone_number"
          :href="contact.phone_number ? `tel:${contact.phone_number}` : ''"
          :value="contact.phone_number"
          icon="i-lucide-phone"
          :title="$t('CONTACT_PANEL.PHONE_NUMBER')"
          show-copy
          :editable="canEdit"
          data-testid="contact-row-phone"
          @update="value => onFieldUpdate('phone_number', value)"
          @close="stopAdding"
        />
        <slot name="externalLookup" />
        <ContactInfoRow
          v-if="formattedWhatsappUsername"
          :value="formattedWhatsappUsername"
          icon="i-ri-whatsapp-line"
          :title="$t('CONTACT_PANEL.WHATSAPP_USERNAME')"
          show-copy
        />
        <ContactInfoRow
          v-if="contact.identifier"
          :value="contact.identifier"
          icon="i-lucide-fingerprint"
          :title="$t('CONTACT_PANEL.IDENTIFIER')"
        />
        <ContactInfoRow
          v-if="isFieldShown('company_name', additionalAttributes.company_name)"
          ref="row-company_name"
          :href="companyLink"
          :value="additionalAttributes.company_name"
          icon="i-lucide-building-2"
          :title="$t('CONTACT_PANEL.COMPANY')"
          :editable="canEdit && !hasCompaniesFeature"
          data-testid="contact-row-company"
          @update="
            value =>
              updateContactField({
                additional_attributes: {
                  ...additionalAttributes,
                  company_name: value,
                },
              })
          "
          @close="stopAdding"
        />
        <ContactInfoRow
          v-if="location || additionalAttributes.location"
          :value="location || additionalAttributes.location"
          icon="i-lucide-map-pin"
          :title="$t('CONTACT_PANEL.LOCATION')"
        >
          <Flag
            v-if="location && countryCode"
            :country="countryCode"
            class="size-3.5"
          />
        </ContactInfoRow>
        <SocialProfileLinks :profiles="socialProfiles" class="my-1" />
        <div
          v-if="missingFields.length"
          class="flex flex-wrap items-center gap-x-3 gap-y-1"
          data-testid="contact-missing-fields"
        >
          <button
            v-for="field in missingFields"
            v-show="addingField !== field.key"
            :key="field.key"
            type="button"
            class="inline-flex items-center gap-1 p-0 text-xs text-n-slate-11 hover:text-n-slate-12"
            :data-testid="`contact-add-${field.key}`"
            @click="startAdding(field.key)"
          >
            <span class="i-lucide-plus size-3" />
            {{ field.label }}
          </button>
        </div>
      </div>
      <div class="flex flex-col w-full gap-2">
        <div class="flex items-center w-full gap-2">
          <ComposeConversation :contact-id="String(contact.id)">
            <template #trigger>
              <NextButton
                v-tooltip.top-end="$t('CONTACT_PANEL.NEW_MESSAGE')"
                :aria-label="$t('CONTACT_PANEL.NEW_MESSAGE')"
                icon="i-ph-chat-circle-dots"
                slate
                faded
                sm
              />
            </template>
          </ComposeConversation>
          <ViewAllConversations />
          <NextButton
            v-if="canEdit"
            v-tooltip.top-end="$t('EDIT_CONTACT.BUTTON_LABEL')"
            :aria-label="$t('EDIT_CONTACT.BUTTON_LABEL')"
            icon="i-ph-pencil-simple"
            slate
            faded
            sm
            @click="toggleEditModal"
          />
          <NextButton
            v-if="canEdit || can('contact_delete')"
            v-tooltip.top-end="$t('CONTACT_PANEL.MORE_ACTIONS')"
            :aria-label="$t('CONTACT_PANEL.MORE_ACTIONS')"
            :aria-expanded="showMoreActions ? 'true' : 'false'"
            icon="i-lucide-ellipsis"
            color="slate"
            :variant="showMoreActions ? 'solid' : 'faded'"
            size="sm"
            data-testid="contact-more-actions-toggle"
            @click="showMoreActions = !showMoreActions"
          />
        </div>
        <div
          v-if="showMoreActions"
          class="flex flex-wrap items-center gap-2"
          data-testid="contact-more-actions"
        >
          <ContactMergeModal v-if="canEdit" :primary-contact="contact">
            <template #trigger>
              <NextButton
                icon="i-ph-arrows-merge"
                :label="$t('CONTACT_PANEL.MERGE_CONTACT')"
                slate
                faded
                xs
                :disabled="uiFlags.isMerging"
              />
            </template>
          </ContactMergeModal>
          <ContactDeleteModal
            v-if="can('contact_delete')"
            :contact="contact"
            @deleted="$emit('panelClose')"
          >
            <template #trigger>
              <NextButton
                icon="i-ph-trash"
                :label="$t('DELETE_CONTACT.BUTTON_LABEL')"
                ruby
                faded
                xs
                :disabled="uiFlags.isDeleting"
                data-testid="contact-delete"
              />
            </template>
          </ContactDeleteModal>
        </div>
      </div>
      <EditContact
        :show="showEditModal"
        :contact="contact"
        @cancel="toggleEditModal"
      />
    </div>
  </div>
</template>
