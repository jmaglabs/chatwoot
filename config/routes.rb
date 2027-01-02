Rails.application.routes.draw do
  # Short links, on their own address: ShortLinks::HostGate is the only way into these paths.
  constraints(->(request) { request.env[ShortLinks::HostGate::FLAG] == true }) do
    get ShortLinks::HostGate::INNER, to: 'short_link_redirects#index', format: false
    get "#{ShortLinks::HostGate::INNER}/:slug", to: 'short_link_redirects#show', format: false
  end

  # AUTH STARTS
  mount_devise_token_auth_for 'User', at: 'auth', controllers: {
    confirmations: 'devise_overrides/confirmations',
    passwords: 'devise_overrides/passwords',
    sessions: 'devise_overrides/sessions',
    token_validations: 'devise_overrides/token_validations',
    omniauth_callbacks: 'devise_overrides/omniauth_callbacks'
  }, via: [:get, :post]

  post 'resend_confirmation', to: 'auth/resend_confirmations#create'

  ## renders the frontend paths only if its not an api only server
  if ActiveModel::Type::Boolean.new.cast(ENV.fetch('CW_API_ONLY_SERVER', false))
    root to: 'api#index'
  else
    root to: 'dashboard#index'

    get '/app', to: 'dashboard#index'
    get '/app/*params', to: 'dashboard#index'
    get '/app/accounts/:account_id/settings/inboxes/new/twitter', to: 'dashboard#index', as: 'app_new_twitter_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/microsoft', to: 'dashboard#index', as: 'app_new_microsoft_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/instagram', to: 'dashboard#index', as: 'app_new_instagram_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/tiktok', to: 'dashboard#index', as: 'app_new_tiktok_inbox'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_twitter_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_email_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_instagram_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/new/:inbox_id/agents', to: 'dashboard#index', as: 'app_tiktok_inbox_agents'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_instagram_inbox_settings'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_tiktok_inbox_settings'
    get '/app/accounts/:account_id/settings/inboxes/:inbox_id', to: 'dashboard#index', as: 'app_email_inbox_settings'
    get '/app/accounts/:account_id/settings/meta', to: 'dashboard#index', as: 'app_meta_settings'
    get '/app/accounts/:account_id/onboarding/inbox-setup', to: 'dashboard#index', as: 'app_onboarding_inbox_setup'

    resource :widget, only: [:show]
    namespace :survey do
      resources :responses, only: [:show]
    end
    resource :slack_uploads, only: [:show]
  end

  get '/health', to: 'health#show'
  # Public page of a conversation video call (the contact joins without login)
  get '/video-call/:token', to: 'video_calls#show', as: :public_video_call, format: false
  # Página dos links dos anúncios do Google: o botão abre o WhatsApp.
  get '/l/:slug', to: 'ad_links#show', as: :ad_link_page, format: false
  post '/l/:slug', to: 'ad_links#create', format: false
  get '/robots.txt', to: 'robots#show', format: false
  get '/api', to: 'api#index'
  # Servidor MCP dos robôs (Claude, Codex etc.), com o token de acesso do robô
  post '/mcp', to: 'mcp#create', format: false
  match '/mcp', to: 'mcp#method_not_allowed', via: [:get, :delete], format: false
  # Referência da API (pública): a página e o arquivo OpenAPI
  get '/api-reference', to: 'api_reference#show', as: :api_reference, format: false
  get '/api-reference/openapi.json', to: 'api_reference#document', as: :api_reference_document, format: false
  namespace :api, defaults: { format: 'json' } do
    namespace :v1 do
      # ----------------------------------
      # start of account scoped api routes
      resources :accounts, only: [:create, :show, :update] do
        member do
          post :update_active_at
          get :cache_keys
        end

        scope module: :accounts do
          namespace :actions do
            resource :contact_merge, only: [:create]
          end
          resource :bulk_actions, only: [:create]
          resources :bulk_operations, only: [:create, :show] do
            post :selection, on: :collection
          end
          resource :onboarding, only: [:update] do
            get :help_center_generation
          end
          resources :agents, only: [:index, :create, :update, :destroy] do
            post :bulk_create, on: :collection
          end
          resources :custom_roles, only: [:index, :create, :update, :destroy]
          namespace :captain do
            resource :preferences, only: [:show, :update]
            resource :tasks, only: [], controller: 'tasks' do
              post :rewrite
              post :summarize
              post :reply_suggestion
              post :follow_up
            end
          end
          resources :agent_bots, only: [:index, :create, :show, :update, :destroy] do
            delete :avatar, on: :member
            post :reset_access_token, on: :member
            post :reset_secret, on: :member
          end
          resources :support_cases, only: [:index, :show, :create] do
            get :summary, on: :collection
            member do
              post :acknowledge
              post :resolve
              post :reply
              post :retry_reply
              post :stop_waiting
            end
          end
          resources :conversation_reminders, only: [:index]
          resource :crm_radar, only: [:show], controller: 'crm_radar'
          namespace :webmail do
            resources :accounts, only: [:index]
            resource :folders, only: [:show]
            resources :threads, only: [:index, :show, :destroy] do
              post :bulk, on: :collection
            end
            resource :compose, only: [:create], controller: 'compose'
            resources :drafts, only: [:index, :show, :create, :update, :destroy]
            resources :remote_folders, only: [:index] do
              resources :messages, only: [:index, :show], controller: 'remote_messages', constraints: { id: /\d+-\d+/ } do
                member do
                  get 'attachments/:index', action: :attachment, constraints: { index: /\d+/ }
                  post :conversation
                end
              end
            end
          end

          namespace :crm do
            resource :comment_agent, only: [:show, :update] do
              post :test
            end
            resource :setup, only: [:show, :update] do
              post :assistant
              post :proposal
              post :apply
            end
            resource :ai_settings, only: [:show, :update] do
              post :use_account_ai, on: :member
            end
            resources :ai_provider_keys, only: [:create, :update, :destroy] do
              post :test_connection, on: :member
            end
            resources :ai_web_search_keys, only: [:update, :destroy], param: :provider do
              post :test_connection, on: :member
            end
            resources :ai_voice_keys, only: [:create, :update, :destroy] do
              post :test_connection, on: :member
            end
            resources :ai_voices, only: [:index] do
              post :sample, on: :collection
            end
            resources :ai_models, only: [:index]
            resources :ai_usages, only: [:index]
            resources :ai_background_runs, only: [:index]
            resource :ai_audit, only: [:show, :update] do
              get :report
              get :evolution
              get :my_summary
            end
            resources :ai_audit_criteria, only: [:create, :update, :destroy]
            resources :ai_audit_reviews, only: [:index, :show]
            resource :my_evaluations, only: [:show]
            resources :ai_audit_conversations, only: [:index] do
              collection do
                get :estimate
                post :audit
                post :mark
              end
            end
            resources :ai_runs, only: [:index, :show]
            resources :ai_team_agents, only: [:index, :update]
            resources :ai_team_threads, only: [:index, :create, :show] do
              post :ask, on: :member
            end
            resources :ai_team_schedules, only: [:index, :create, :update, :destroy]
            resource :ai_voice_talk, only: [:show] do
              post :transcribe
              post :speak
            end
            resources :ai_team_activities, only: [:index] do
              member do
                post :approve
                post :reject
              end
            end
            resource :needs_you, only: [:show], controller: 'needs_you'
            resources :ai_action_approvals, only: [:index] do
              member do
                post :approve
                post :reject
              end
            end
            resource :ai_reply_suggestion, only: [:show, :create]
            resources :ai_deliveries, only: [:index, :destroy] do
              post :retry, on: :member
            end
            resources :ai_routines, only: [:index, :create, :update, :destroy]
            resource :ai_agent_store, only: [:show], controller: 'ai_agent_store' do
              post :hire
              post :interview
              post :proposal
              post :create_agent
            end
            resources :ai_agents, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :ask
                put :draft, action: :save_draft
                delete :draft, action: :discard_draft
                post :publish
                post :test
                post :test_media
              end
              resources :versions, only: [:index, :show], controller: 'ai_agent_versions' do
                post :restore, on: :member
              end
            end
            resources :ai_routers, only: [:index, :show, :create, :update, :destroy] do
              post :test, on: :collection
            end
            resources :ai_mcp_accesses, only: [:index, :create, :update, :destroy]
            resources :ai_tools, only: [:index, :show, :create, :update, :destroy] do
              post :test, on: :collection
              post :discover, on: :collection
            end
            resources :ai_handoffs, only: [:index] do
              get :summary, on: :collection
              member do
                post :acknowledge
                post :resolve
              end
            end
            resources :ai_budget_alerts, only: [:index] do
              get :summary, on: :collection
              post :acknowledge, on: :member
            end
            resources :activities, only: [:index]
            resources :goals, only: [:index, :create, :update, :destroy] do
              get :progress, on: :collection
            end
            resource :ai_evolution, only: [:show], controller: 'ai_evolution'
            resources :conversation_analyses, only: [:show] do
              collection do
                get :choices
                get :estimate
                post :analyze_many
                get :progress
                post :cancel
              end
              member do
                post :analyze
                post :settle
              end
            end
            resources :attendance, only: [:index], controller: 'attendance' do
              member do
                post :take
                post :transfer
                get :targets
              end
            end
            resource :send_settings, only: [:show, :update]
            resource :meta_connection, only: [:show, :update] do
              post :check_token
              post :test_event
              resource :ad_accounts, only: [:show, :update], controller: 'meta_ad_accounts'
              resources :inboxes, only: [:update], controller: 'meta_datasets', param: :inbox_id do
                post :link_dataset, on: :member
              end
              resources :events, only: [:index], controller: 'meta_conversion_events' do
                post :resend, on: :member
              end
            end
            resource :google_connection, only: [:show, :destroy] do
              post :authorization
              resource :ad_accounts, only: [:show, :update], controller: 'google_ad_accounts'
            end
            resources :ad_links, only: [:index, :create, :update, :destroy]
            resources :knowledge_items, only: [:index, :create, :update, :destroy] do
              post :organize, on: :collection
            end
            resources :knowledge_files, only: [:index, :show, :create, :update, :destroy] do
              member do
                get :download
                post :topics
                delete :topics, action: :discard_topics
                post :confirm_topics
              end
            end
            resources :contact_memories, only: [:index, :create, :update, :destroy]
            resources :company_memories, only: [:index, :create, :update, :destroy]
            resource :contact_owner, only: [:show, :update, :destroy]
            resource :knowledge_learning, only: [:show, :create, :destroy]
            resources :knowledge_suggestions, only: [:index] do
              post :bulk_review, on: :collection
              member do
                post :approve
                post :reject
              end
            end
            resources :ads, only: [:index, :show]
            resource :ad_report, only: [:show]
            resources :lead_sources, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :test, action: :send_test
                post :regenerate_token
                get :events
              end
            end
            resources :lead_rules, only: [:index, :show, :create, :update, :destroy] do
              member do
                get :existing_contacts
                post :existing_contacts, action: :mark_existing_contacts
              end
            end
            resource :won_card_leads, only: [:show, :create]
            resources :lead_views, only: [:index, :create, :update, :destroy]
            resource :company_search, only: [:show], controller: 'company_search' do
              post :leads
            end
            resources :funnels, only: [:index, :show, :create, :update, :destroy] do
              resources :stages, only: [:index, :create, :update, :destroy] do
                post :reorder, on: :collection
              end
              resource :members, only: [:show, :update]
              resource :inboxes, only: [:show, :update]
              resource :metrics, only: [:show]
              resources :tasks, only: [:index, :show, :create, :update, :destroy] do
                post :move, on: :member
              end
            end
            resources :followup_runs, only: [:index] do
              member do
                post :pause
                post :resume
                post :cancel
              end
            end
            resources :chatbots, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :duplicate
                put :draft, action: :save_draft
                delete :draft, action: :discard_draft
                post :publish
                post :test
                post :media
              end
              resources :versions, only: [:index, :show], controller: 'chatbot_versions' do
                post :restore, on: :member
              end
            end
            resources :followup_flows, only: [:index, :show, :create, :update, :destroy] do
              collection do
                get :templates
                post :from_template
              end
              member do
                post :duplicate
                get :runs
              end
            end
            resources :campaigns, only: [:index, :show, :create, :update, :destroy] do
              post :preview, on: :collection
              member do
                post :start
                post :cancel
              end
            end
          end
          resources :contact_inboxes, only: [] do
            collection do
              post :filter
            end
          end
          resources :assignable_agents, only: [:index]
          resources :callbacks, only: [] do
            collection do
              post :register_facebook_page
              get :register_facebook_page
              post :facebook_pages
              post :reauthorize_page
            end
          end
          resources :canned_responses, only: [:index, :create, :update, :destroy]
          resources :automation_rules, only: [:index, :create, :show, :update, :destroy] do
            post :clone
          end
          resources :macros, only: [:index, :create, :show, :update, :destroy] do
            post :execute, on: :member
          end
          resources :campaigns, only: [:index, :create, :show, :update, :destroy]
          resources :dashboard_apps, only: [:index, :show, :create, :update, :destroy]
          namespace :channels do
            resource :twilio_channel, only: [:create]
          end
          resources :conversations, only: [:index, :create, :show, :update, :destroy] do
            collection do
              get :meta
              get :search
              get :unread_counts, to: 'conversations/unread_counts#index'
              post :filter
              get :selection
              post :filter_selection
            end
            scope module: :conversations do
              resources :messages, only: [:index, :create, :destroy, :update] do
                resource :reaction, only: [:create, :destroy], controller: 'message_reactions'
                member do
                  post :translate
                  post :retry
                  get :details, to: 'message_details#show'
                end
              end
              resource :contact_info_request, only: [:show, :create]
              resources :whatsapp_flows, only: [:index, :create]
              resource :payment_request, only: [:show, :create]
              resource :shared_attachment, only: [:show] do
                post :location
                post :contacts
                post :map_link
              end
              resources :assignments, only: [:create]
              resources :labels, only: [:create, :index]
              resources :crm_tasks, only: [:index, :create]
              resources :crm_followup_runs, only: [:index, :create] do
                member do
                  post :pause
                  post :resume
                  post :cancel
                end
              end
              resources :macro_runs, only: [:index] do
                post :cancel, on: :member
              end
              resource :participants, only: [:show, :create, :update, :destroy]
              resource :co_assignees, only: [:show, :update]
              resource :attendance, only: [] do
                post :transfer
                post :invite
                post :remove
                post :leave
              end
              resource :video_call, only: [:show, :create, :destroy] do
                post :send_link
              end
              resources :reminders, only: [:index, :create, :update, :destroy] do
                post :complete, on: :member
              end
              resources :exports, only: [:index, :show, :create] do
                get :download, on: :member
              end
              resource :direct_uploads, only: [:create]
              resource :draft_messages, only: [:show, :update, :destroy]
              resource :suggestions, only: [] do
                get :labels
                get :priority
              end
            end
            member do
              post :mute
              post :unmute
              post :transcript
              post :toggle_status
              post :toggle_priority
              post :toggle_typing_status
              post :update_last_seen
              post :unread
              post :custom_attributes
              post :destroy_custom_attributes
              get :attachments
            end
          end

          resources :search, only: [:index] do
            collection do
              get :conversations
              get :messages
              get :contacts
              get :articles
            end
          end

          resources :companies, only: [:index, :show, :create, :update, :destroy] do
            collection do
              get :search
            end
            member do
              post :destroy_custom_attributes
              delete :avatar
            end
            scope module: :companies do
              resources :contacts, only: [:index, :create, :destroy] do
                collection do
                  get :search
                end
              end
              resources :conversations, only: [:index] do
                collection do
                  post :filter
                end
              end
              resources :notes, only: [:index]
            end
          end
          resources :contacts, only: [:index, :show, :update, :create, :destroy] do
            collection do
              get :active
              get :search
              post :filter
              post :import
              post :export
            end
            member do
              get :contactable_inboxes
              post :destroy_custom_attributes
              delete :avatar
            end
            scope module: :contacts do
              resources :conversations, only: [:index]
              resources :contact_inboxes, only: [:create]
              resources :labels, only: [:create, :index]
              resources :notes
              resource :blacklist, only: [:show, :create, :destroy]
              resource :crm_opt_out, only: [:show, :create, :destroy]
              resource :crm_ai_block, only: [:show, :create, :destroy]
              resource :crm_lead, only: [:show, :create, :update, :destroy]
              resource :anonymization, only: [:show, :create]
              get :attachments, to: 'attachments#index'
            end
          end
          resources :contact_blacklist_entries, only: [:index, :destroy]
          namespace :lgpd do
            resource :retention, only: [:show, :update], controller: 'retention'
            resources :requests, only: [:index, :create, :update]
            resources :anonymizations, only: [:index]
          end
          resources :background_works, only: [:index]
          resources :data_exports, only: [:index, :show, :create] do
            post :preview, on: :collection
            post :retry, on: :member
            member do
              get :download
              post :rerun
            end
          end
          resources :data_imports, only: [:index, :show, :create] do
            collection do
              post :validate_source
            end
            member do
              post :start
              post :retry, action: :retry_import
              post :abandon
              get :error_logs
              get :skip_logs
              get :rejected_rows
            end
          end
          resources :csat_survey_responses, only: [:index] do
            collection do
              get :metrics
              get :download
            end
          end

          resources :custom_attribute_definitions, only: [:index, :show, :create, :update, :destroy]
          resources :custom_filters, only: [:index, :show, :create, :update, :destroy]
          resources :whatsapp_flows, only: [:index]
          resources :call_logs, only: [:index] do
            collection do
              get :twilio_call
            end
          end
          resources :instagram_posts, only: [:index] do
            post :sync, on: :collection
            post :sync_comments, on: :member
          end
          namespace :social do
            resources :posts, only: [:index] do
              post :sync, on: :collection
            end
            resources :files, only: [:index, :create, :update, :destroy] do
              get :uses, on: :member
            end
            resources :collections, only: [:index, :create, :update, :destroy]
            resources :connections, only: [:index]
            resource :overview, only: [:show]
            resources :story_rules, only: [:index, :create, :update, :destroy] do
              get :history, on: :member
            end
            resources :publications, only: [:index, :show, :create, :update, :destroy] do
              member do
                post :publish
                post :cancel
                post :retry
                post :confirm
              end
            end
          end
          resources :instagram_comments, only: [:index, :destroy] do
            member do
              post :reply
              post :private_reply
              post :approve_suggestion
              post :discard_suggestion
              post :hide
              post :unhide
            end
          end
          resource :instagram_comment_reply_all, only: [:show, :create, :destroy], controller: 'instagram_comment_reply_all'
          resources :instagram_comment_automations, only: [:index, :show, :create, :update, :destroy] do
            get :runs, on: :member
          end
          resources :twilio_voice_menus, only: [:index, :show, :create, :update, :destroy] do
            member do
              post :duplicate
              post :greeting_audio, action: :attach_greeting_audio
              delete :greeting_audio, action: :remove_greeting_audio
            end
          end
          resources :twilio_voice_calls, only: [:index, :show, :create] do
            collection do
              get :origins
              get :preflight
              get :token
            end
            member do
              post :accept
              post :hangup
              get :transfer_targets
              post :transfer
              post :decline_transfer
              get :recording
            end
          end
          resources :whatsapp_voice_calls, only: [:index, :show, :create] do
            collection do
              get :outbound_status
              post :request_permission
            end
            member do
              post :pre_accept
              post :accept
              post :reject
              post :terminate
              get :recording
              get :transcript
            end
          end
          resource :branded_email_layout, only: [:show, :update]
          resources :inboxes, only: [:index, :show, :create, :update, :destroy] do
            get :assignable_agents, on: :member
            get :campaigns, on: :member
            get :agent_bot, on: :member
            get :message_templates, on: :member
            post :set_agent_bot, on: :member
            delete :avatar, on: :member
            post :sync_templates, on: :member
            put :whatsapp_business_management_token, on: :member
            get :health, on: :member
            get :whatsapp_account_notices, on: :member
            post :register_webhook, on: :member
            post :reset_secret, on: :member
            post :rotate_hmac_token, on: :member
            resource :whatsapp_voice_call_settings, only: [:show, :update], controller: 'inboxes/whatsapp_voice_call_settings' do
              get :meta_status
              post :meta_calling
              post :meta_sip_off
            end
            resource :whatsapp_secret, only: [:show], controller: 'inboxes/whatsapp_secrets'
            resource :whatsapp_webhook_check, only: [:show], controller: 'inboxes/whatsapp_webhook_checks'
            resource :whatsapp_meta_app, only: [:show, :update], controller: 'inboxes/whatsapp_meta_apps'
            resource :twilio_voice_ai_test, only: [:create], controller: 'inboxes/twilio_voice_ai_tests' do
              post :finish
            end
            resource :whatsapp_business_profile, only: [:update], controller: 'inboxes/whatsapp_business_profiles'
            resources :whatsapp_templates, only: [:create, :update, :destroy], controller: 'inboxes/whatsapp_templates'
            resource :whatsapp_template_usage, only: [:show], controller: 'inboxes/whatsapp_template_usages'
            resources :whatsapp_flows, only: [:index, :create, :update, :destroy], controller: 'inboxes/whatsapp_flows' do
              post :sync, on: :collection
              get :flow_json, on: :member
              post :upload_json, on: :member
              post :publish, on: :member
              post :deprecate, on: :member
            end
            resource :automation, only: [:destroy], controller: 'inboxes/automations'
            resource :ai_agents, only: [:show, :update], controller: 'inboxes/ai_agents'
            resource :chatbots, only: [:show, :update], controller: 'inboxes/chatbots'
            resource :messenger_profile, only: [:show, :update], controller: 'inboxes/messenger_profiles'
            resource :crm_send_guard, only: [:show, :update], controller: 'inboxes/crm_send_guards'
            resources :crm_outbound_messages, only: [:index], controller: 'inboxes/crm_outbound_messages'

            resource :csat_template, only: [:show, :create], controller: 'inbox_csat_templates' do
              post :analyze, on: :collection
            end
          end

          resources :inbox_members, only: [:create, :show], param: :inbox_id do
            collection do
              delete :destroy
              patch :update
            end
          end
          resources :labels, only: [:index, :show, :create, :update, :destroy]

          resources :notifications, only: [:index, :update, :destroy] do
            collection do
              post :read_all
              get :unread_count
              get :summary
              post :destroy_all
              post :bulk_update
            end
            member do
              post :snooze
              post :unread
            end
          end
          resources :attendance_notices, only: [:index] do
            post :close, on: :collection
            member do
              post :accept
              post :refuse
            end
          end
          resource :notification_settings, only: [:show, :update]
          resource :my_performance, only: [:show], controller: 'my_performance' do
            get :ratings
          end

          resources :teams do
            resources :team_members, only: [:index, :create] do
              collection do
                delete :destroy
                patch :update
              end
            end
          end

          # Assignment V2 Routes
          resources :assignment_policies do
            resources :inboxes, only: [:index, :create, :destroy], module: :assignment_policies
          end

          resources :agent_capacity_policies, only: [:index, :show, :create, :update, :destroy] do
            scope module: :agent_capacity_policies do
              resources :users, only: [:index, :create, :destroy]
              resources :inbox_limits, only: [:create, :update, :destroy]
            end
          end

          resources :inboxes, only: [] do
            resource :assignment_policy, only: [:show, :create, :destroy], module: :inboxes
          end

          namespace :twitter do
            resource :authorization, only: [:create]
          end

          namespace :microsoft do
            resource :authorization, only: [:create]
          end

          namespace :google do
            resource :authorization, only: [:create]
          end

          # Google Business Profile (Google Meu Negócio): the logins and the profiles the account uses
          resources :google_business_connections, only: [:index, :destroy] do
            post :authorization, on: :collection
            resources :available_profiles, only: [:index, :create], controller: 'google_business_available_profiles'
          end
          resources :google_business_profiles, only: [:update, :destroy] do
            resources :posts, only: [:index], controller: 'google_business_posts'
            resources :photos, only: [:index, :create, :destroy], controller: 'google_business_photos'
            resource :details, only: [:show, :update], controller: 'google_business_details'
            resource :performance, only: [:show], controller: 'google_business_performance' do
              get :keywords
            end
          end
          resources :google_business_reviews, only: [:index] do
            collection do
              get :summary
              post :sync
              resource :backlog, only: [:show, :create, :destroy], controller: 'google_business_review_backlogs', as: :google_business_review_backlog
            end
            resource :reply, only: [:create, :update, :destroy], controller: 'google_business_review_replies'
            resource :suggestion, only: [:update, :destroy], controller: 'google_business_review_suggestions'
          end

          namespace :instagram do
            resource :authorization, only: [:create]
            post 'accounts', to: 'connections#accounts'
            resources :connections, only: [:create]
          end

          namespace :tiktok do
            resource :authorization, only: [:create]
          end

          namespace :notion do
            resource :authorization, only: [:create]
          end

          namespace :whatsapp do
            resource :authorization, only: [:create]
            post 'manual/preview', to: 'manual_setup#preview'
            post 'manual/connect', to: 'manual_setup#connect'
            get 'manual/:inbox_id/webhook_status', to: 'manual_setup#webhook_status'
            post 'manual/:inbox_id/setup_webhook', to: 'manual_setup#setup_webhook'
            get 'waha/:inbox_id/session', to: 'waha_sessions#show'
            post 'waha/:inbox_id/reconnect', to: 'waha_sessions#reconnect'
            post 'waha/:inbox_id/disconnect', to: 'waha_sessions#disconnect'
          end

          resources :webhooks, only: [:index, :create, :update, :destroy]
          # Short links (the Links system). They exist only with SHORT_LINKS_DOMAIN in the installation.
          resources :short_links, only: [:index, :show, :create, :update, :destroy] do
            collection do
              get :report
              get :campaigns
            end
          end
          resources :audit_logs, only: [:index]
          resource :activity_log, only: [:show], controller: 'activity_log'
          namespace :integrations do
            resource :stripe, controller: 'stripe', only: [:show, :destroy] do
              post :auth
              get :customer
            end
            resource :weather_forecast, controller: 'weather_forecast', only: [:show, :update] do
              get :cities
              get :forecast
            end
            resource :external_contact_lookup, controller: 'external_contact_lookup', only: [:show, :update] do
              post :regenerate_token
              post :test
              get :lookup
            end
            resources :apps, only: [:index, :show]
            resources :hooks, only: [:show, :create, :update, :destroy] do
              member do
                post :process_event
              end
            end
            resource :slack, only: [:create, :update, :destroy], controller: 'slack' do
              member do
                get :list_all_channels
                post :auth
              end
            end
            resource :shopify_storefront_widget, only: [:show, :update]
            resource :shopify_custom_app, controller: 'shopify_custom_apps', only: [:show, :create, :update, :destroy]
            resource :shopify, controller: 'shopify', only: [:destroy] do
              collection do
                post :auth
                post :complete_install
                get :orders
              end
            end
            resource :linear, controller: 'linear', only: [] do
              collection do
                delete :destroy
                get :teams
                get :team_entities
                post :create_issue
                post :link_issue
                post :unlink_issue
                get :search_issue
                get :linked_issues
              end
            end
            resource :notion, controller: 'notion', only: [] do
              collection do
                delete :destroy
              end
            end
          end
          resources :portals do
            member do
              patch :archive
              delete :logo
              delete :remove_locale
              post :send_instructions
              get :ssl_status
            end
            resources :categories do
              post :reorder, on: :collection
            end
            namespace :articles do
              resource :bulk_actions, only: [] do
                post :translate
                patch :update_status
                patch :update_category
                delete :delete_articles
              end
            end
            resources :articles do
              post :reorder, on: :collection
              get :preview_token, on: :member
              resources :versions, only: [:index, :show], controller: 'articles/versions' do
                post :restore, on: :member
              end
            end
          end

          resources :upload, only: [:create]
        end
      end
      # end of account scoped api routes
      # ----------------------------------

      namespace :integrations do
        resources :webhooks, only: [:create]
      end

      resource :profile, only: [:show, :update] do
        delete :avatar, on: :collection
        member do
          post :availability
          post :auto_offline
          post :work_preferences
          put :set_active_account
          post :resend_confirmation
          post :reset_access_token
        end

        # MFA routes
        scope module: 'profile' do
          resource :mfa, controller: 'mfa', only: [:show, :create, :destroy] do
            post :verify
            post :backup_codes
          end
          resources :sessions, only: [:index, :destroy]
        end
      end

      resource :notification_subscriptions, only: [:create, :destroy]

      namespace :widget do
        resource :direct_uploads, only: [:create]
        resource :config, only: [:create]
        resources :campaigns, only: [:index]
        resources :events, only: [:create]
        resources :messages, only: [:index, :create, :update]
        resources :conversations, only: [:index, :create] do
          collection do
            post :destroy_custom_attributes
            post :set_custom_attributes
            post :update_last_seen
            post :toggle_typing
            post :transcript
            get  :toggle_status
          end
        end
        resource :contact, only: [:show, :update] do
          collection do
            post :destroy_custom_attributes
            patch :set_user
          end
        end
        resources :inbox_members, only: [:index]
        resources :labels, only: [:create, :destroy]
      end
    end

    namespace :v2 do
      resources :accounts, only: [:create] do
        scope module: :accounts do
          resources :summary_reports, only: [] do
            collection do
              get :agent
              get :team
              get :inbox
              get :label
              get :channel
            end
          end
          resources :reports, only: [:index] do
            collection do
              get :summary
              get :bot_summary
              get :agents
              get :inboxes
              get :labels
              get :teams
              get :conversations
              get :conversations_summary
              get :conversation_traffic
              get :drilldown
              get :bot_metrics
              get :inbox_label_matrix
              get :first_response_time_distribution
              get :outgoing_messages_count
            end
          end
          resources :live_reports, only: [] do
            collection do
              get :conversation_metrics
              get :grouped_conversation_metrics
            end
          end
          resource :email_report, only: [:show]
          resource :sales_report, only: [:show]
          resource :ai_report, only: [:show]
          resource :call_report, only: [:show]
        end
      end
    end
  end

  # ----------------------------------------------------------------------
  # Routes for platform APIs
  namespace :platform, defaults: { format: 'json' } do
    namespace :api do
      namespace :v1 do
        resources :users, only: [:create, :show, :update, :destroy] do
          member do
            get :login
            post :token
          end
        end
        resources :agent_bots, only: [:index, :create, :show, :update, :destroy] do
          delete :avatar, on: :member
        end
        resources :accounts, only: [:index, :create, :show, :update, :destroy] do
          resources :account_users, only: [:index, :create] do
            collection do
              delete :destroy
            end
          end
          resources :email_channel_migrations, only: [:create]
        end
      end
    end
  end

  # ----------------------------------------------------------------------
  # Routes for inbox APIs Exposed to contacts
  namespace :public, defaults: { format: 'json' } do
    namespace :api do
      namespace :v1 do
        resources :inboxes do
          scope module: :inboxes do
            resources :contacts, only: [:create, :show, :update] do
              resources :conversations, only: [:index, :create, :show] do
                member do
                  post :toggle_status
                  post :toggle_typing
                  post :update_last_seen
                end

                resources :messages, only: [:index, :create, :update]
              end
            end
          end
        end

        resources :csat_survey, only: [:show, :update]
      end
    end
  end

  get 'hc/:slug', to: 'public/api/v1/portals#show'
  get 'hc/:slug/sitemap.xml', to: 'public/api/v1/portals#sitemap'
  get 'hc/:slug/:locale', to: 'public/api/v1/portals#show', as: :public_portal_locale
  get 'hc/:slug/:locale/search', to: 'public/api/v1/portals/search#index', as: :portal_search
  get 'hc/:slug/:locale/articles', to: 'public/api/v1/portals/articles#index', as: :public_portal_articles
  get 'hc/:slug/:locale/categories', to: 'public/api/v1/portals/categories#index'
  get 'hc/:slug/:locale/categories/:category_slug', to: 'public/api/v1/portals/categories#show', as: :public_portal_category
  get 'hc/:slug/:locale/categories/:category_slug/articles', to: 'public/api/v1/portals/articles#index'
  get 'hc/:slug/articles/:article_slug.png', to: 'public/api/v1/portals/articles#tracking_pixel'
  get 'hc/:slug/articles/:article_slug.md', to: 'public/api/v1/portals/articles#show_markdown', as: :public_portal_article_markdown,
                                            defaults: { format: :md }
  get 'hc/:slug/articles/:article_slug', to: 'public/api/v1/portals/articles#show', as: :public_portal_article

  # ----------------------------------------------------------------------
  # Used in mailer templates
  scope path: 'app', as: 'app' do
    resources :accounts, only: [:show] do
      resources :conversations, only: [:show]
    end
  end

  # ----------------------------------------------------------------------
  # Routes for channel integrations
  mount Integrations::Facebook::WebhookServer, at: 'bot'
  get 'webhooks/twitter', to: 'api/v1/webhooks#twitter_crc'
  post 'webhooks/twitter', to: 'api/v1/webhooks#twitter_events'
  # Lead sources ("Fontes de captação"): public address that receives leads.
  post 'crm/leads/:token', to: 'crm/leads#create', as: :crm_lead_intake, format: false
  post 'webhooks/line/:line_channel_id', to: 'webhooks/line#process_payload'
  post 'webhooks/telegram/:bot_token', to: 'webhooks/telegram#process_payload'
  post 'webhooks/sms/:phone_number', to: 'webhooks/sms#process_payload'
  # One callback URL for every WhatsApp Cloud number; the inbox comes from the payload (JMAG Labs fork).
  get 'webhooks/whatsapp', to: 'webhooks/whatsapp_unified#verify'
  post 'webhooks/whatsapp', to: 'webhooks/whatsapp_unified#process_payload'
  get 'webhooks/whatsapp/:phone_number', to: 'webhooks/whatsapp#verify'
  post 'webhooks/whatsapp/:phone_number', to: 'webhooks/whatsapp#process_payload'
  post 'webhooks/waha/:webhook_token', to: 'webhooks/waha#process_payload'
  post 'webhooks/whatsapp_qr/:provider/:webhook_token', to: 'webhooks/whatsapp_qr#process_payload'
  get 'webhooks/instagram', to: 'webhooks/instagram#verify'
  post 'webhooks/instagram', to: 'webhooks/instagram#events'
  post 'webhooks/tiktok', to: 'webhooks/tiktok#events'
  post 'webhooks/shopify/accounts/:account_id', to: 'webhooks/shopify#events'
  post 'webhooks/stripe_app', to: 'webhooks/stripe_app#events'
  post 'webhooks/shopify', to: 'webhooks/shopify#events'

  namespace :twitter do
    resource :callback, only: [:show]
  end

  namespace :stripe do
    resource :callback, only: [:show]
  end
  namespace :linear do
    resource :callback, only: [:show]
  end

  namespace :shopify do
    get 'accounts/:account_id/callback', to: 'custom_callbacks#show'
    resource :callback, only: [:show]
  end

  namespace :twilio do
    resources :callback, only: [:create]
    resources :delivery_status, only: [:create]
    # "Ligação (Twilio)" inboxes (JMAG Labs fork)
    post 'voice/outbound', to: 'voice_calls#outbound', as: :voice_outbound
    post 'voice/:webhook_token/incoming', to: 'voice_calls#incoming', as: :voice_incoming
    post 'voice/:webhook_token/:event', to: 'voice_calls#event', as: :voice_event,
                                        constraints: { event: /status|dial_complete|conference|recording|ai_done|menu|forward_done|voicemail_done/ }
    # Media Stream WebSocket of a call answered by the AI (rack.hijack inside Puma)
    get 'voice/:webhook_token/media_stream', to: ->(env) { TwilioVoice::Ai::StreamEndpoint.call(env) }, as: :voice_media_stream
  end

  get 'microsoft/callback', to: 'microsoft/callbacks#show'
  get 'google/callback', to: 'google/callbacks#show'
  get 'google_ads/callback', to: 'google_ads/callbacks#show'
  get 'google_business/callback', to: 'google_business/callbacks#show'
  get 'instagram/callback', to: 'instagram/callbacks#show'
  get 'tiktok/callback', to: 'tiktok/callbacks#show'
  get 'notion/callback', to: 'notion/callbacks#show'
  # ----------------------------------------------------------------------
  # Routes for external service verifications
  get '.well-known/assetlinks.json' => 'android_app#assetlinks'
  get '.well-known/apple-app-site-association' => 'apple_app#site_association'
  get '.well-known/microsoft-identity-association.json' => 'microsoft#identity_association'

  # ----------------------------------------------------------------------
  # Internal Monitoring Routes
  require 'sidekiq/web'
  require 'sidekiq/cron/web'

  devise_for :super_admins, path: 'super_admin', controllers: { sessions: 'super_admin/devise/sessions' },
                            skip: [:passwords, :registrations, :confirmations]
  devise_scope :super_admin do
    get 'super_admin/logout', to: 'super_admin/devise/sessions#destroy'
    namespace :super_admin do
      root to: 'dashboard#index'

      resource :app_config, only: [:show, :create] do
        post :test_waha, on: :member
      end
      resource :user_diagnostics, only: [:show, :create] do
        post :destroy_subscriptions, on: :collection
      end

      # order of resources affect the order of sidebar navigation in super admin
      resources :accounts, only: [:index, :new, :create, :show, :edit, :update, :destroy] do
        post :seed, on: :member
        post :reset_cache, on: :member
        patch :branding, on: :member
        patch :modules, on: :member
        post :create_user, on: :member
      end
      resources :users, only: [:index, :new, :create, :show, :edit, :update, :destroy] do
        delete :avatar, on: :member, action: :destroy_avatar
        post :resend_confirmation, on: :member
        post :impersonate, on: :member
        post :impersonation_link, on: :member
        post :check_email_suppression, on: :member
        post :clear_email_suppression, on: :member
        post :send_test_email, on: :member
      end

      resources :access_tokens, only: [:index, :show]
      resources :installation_configs, only: [:index, :new, :create, :show, :edit, :update]
      # Bots belong to each account and are managed there; old links land on the dashboard.
      get 'agent_bots(/*path)', to: redirect('/super_admin', status: 302)
      resources :platform_apps, only: [:index, :new, :create, :show, :edit, :update, :destroy]
      resources :platform_banners
      resource :instance_status, only: [:show] do
        post :run_database_backup
        post :run_database_restore_check
      end
      resources :webhook_audits, only: [:index, :show]
      resources :email_audits, only: [:index, :show]

      resources :search, only: [] do
        collection do
          get :accounts
          get :users
        end
      end

      resource :settings, only: [:show] do
        get :refresh, on: :collection
      end
      # One page for every WhatsApp provider; each card opens that provider's app config page.
      get 'settings/whatsapp', to: 'whatsapp_providers#show', as: :whatsapp_providers
      # URL and key of the WhatsApp providers linked by QR code through a third party API (Whatsapp::Qr).
      constraints provider: /evolution|uazapi|zapi/ do
        get 'settings/whatsapp/:provider', to: 'whatsapp_qr_settings#show', as: :whatsapp_qr_settings
        patch 'settings/whatsapp/:provider', to: 'whatsapp_qr_settings#update'
        # The test button submits the settings form (PATCH) to this address, so nothing has to be saved first.
        patch 'settings/whatsapp/:provider/test', to: 'whatsapp_qr_settings#test', as: :test_whatsapp_qr_settings
      end
      # Rules of the WhatsApp service window, its change history and what was applied to each call and conversation.
      resource :whatsapp_service_window, path: 'settings/whatsapp/service_window', only: [:show, :update]
      # SMTP server of the system emails; wins over the SMTP_* environment variables.
      resource :smtp_settings, path: 'settings/smtp', only: [:show, :update, :destroy] do
        post :send_test, on: :member
      end
      # Which account resources (AccountModules) a new account starts with.
      resource :new_account_modules, path: 'settings/new_account_resources', only: [:show, :update]

      # resources that doesn't appear in primary navigation in super admin
      resources :account_users, only: [:new, :create, :show, :destroy]
    end
    authenticated :super_admin do
      mount Sidekiq::Web => '/monitoring/sidekiq'
    end
  end

  namespace :installation do
    get 'onboarding', to: 'onboarding#index'
    post 'onboarding', to: 'onboarding#create'
  end

  # ---------------------------------------------------------------------
  # Routes for swagger docs
  get '/swagger/*path', to: 'swagger#respond'
  get '/swagger', to: 'swagger#respond'

  # ----------------------------------------------------------------------
  # Routes for testing
  resources :widget_tests, only: [:index] unless Rails.env.production?
end
