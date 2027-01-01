Rails.application.routes.draw do
  root "home#show"

  get "cfp/:slug", to: "public_cfps#show", as: :public_cfp
  resource :session, only: %i[new create destroy]
  get "magic_links/:token", to: "magic_links#show", as: :magic_link
  resource :passkey_verification, only: %i[new create] do
    post :options
  end
  get "passkey_enrollments/:token", to: "passkey_enrollments#show", as: :passkey_enrollment
  post "passkey_enrollments/:token/options", to: "passkey_enrollments#options", as: :passkey_enrollment_options
  post "passkey_enrollments/:token", to: "passkey_enrollments#create"
  resources :passkeys, only: %i[index destroy] do
    post :add, on: :collection
  end
  get "privileged_invitations/:token", to: "privileged_invitations#show", as: :privileged_invitation
  post "privileged_invitations/:token", to: "privileged_invitations#create"
  get "talk_invitations/:token", to: "talk_invitations#show", as: :talk_invitation
  post "talk_invitations/:token", to: "talk_invitations#create"

  post "webhooks/resend", to: "webhooks/resend#create"

  namespace :speaker do
    resource :dashboard, only: :show, controller: :dashboard
    resource :profile, only: %i[edit update]
    resources :proposals, only: %i[new edit update destroy] do
      member do
        get :preview
        patch :submit
        patch :retract
      end
    end
  end

  namespace :organizer do
    resources :incoming_emails, only: %i[index show] do
      resources :replies, only: :create, controller: :inbox_replies do
        post :preview, on: :collection
      end
      member do
        post :read
        post :unread
        post :retry_import
        get :download
      end
    end
    resource :inbox_settings, only: %i[edit update]
    resource :inbox_sync, only: :create
    resources :push_subscriptions, only: %i[index create destroy]
    resources :api_keys, only: %i[index create destroy]
    resource :setup, only: %i[edit update], controller: :setup do
      post :publish
      post :unpublish
    end
    resources :speaker_mailing_lists, only: %i[index create show update] do
      member do
        post :add_recipient
        delete :remove_recipient
        post :add_speakers
        get :preview
        post :send_email
      end
    end
    resources :submissions, only: :index
    get "talk_decisions", to: "talk_decisions#index", as: :talk_decisions
    patch "talk_decisions/templates", to: "talk_decisions#update_templates", as: :update_templates_talk_decisions
    post "talk_decisions/bulk_decide", to: "talk_decisions#bulk_decide", as: :bulk_decide_talk_decisions
    post "talk_decisions/preview_email", to: "talk_decisions#preview_email", as: :preview_email_talk_decisions
    post "talk_decisions/bulk_send_email", to: "talk_decisions#bulk_send_email", as: :bulk_send_email_talk_decisions
    post "talk_decisions/test_email", to: "talk_decisions#test_email", as: :test_email_talk_decisions
    resources :talk_decisions, only: [] do
      member do
        patch :decide
        post :send_email
      end
    end
    resources :proposals, only: :show
    resources :audit_events, only: :index
    resources :email_deliveries, only: :index do
      post :retry, on: :member
    end
    resources :reviewers, only: %i[index create destroy]
    resource :rubric, only: %i[edit update]
    resource :review_progress, only: :show, controller: :review_progress
    resources :privileged_memberships, only: %i[index create destroy] do
      post :revoke_sessions, on: :member
      post :revoke_invitation, on: :collection
    end
    resources :schedule_rails do
      resources :schedule_slots, except: :index do
        patch :move_up, on: :member
        patch :move_down, on: :member
      end
    end
  end

  namespace :reviewer do
    resources :api_keys, only: %i[index create destroy]
    resource :queue, only: :show
    resources :assignments, only: :show do
      resource :review, only: %i[update] do
        patch :submit
        patch :reopen
      end
      patch :conflict
    end
  end

  namespace :review_administration do
    resources :submissions, only: %i[index show] do
      resources :comments, only: :create, controller: :shared_comments
    end
  end

  namespace :program_lead do
    resource :comparison, only: :show
    resources :proposals, only: [] do
      member do
        patch :shortlist
        patch :reveal_identity
      end
    end
  end

  namespace :api do
    namespace :v1 do
      namespace :reviewer do
        resources :proposals, only: :index do
          resource :rating, only: :update do
            post :submit
            post :reopen
          end
        end
      end

      namespace :organizer do
        resources :proposals, only: :index do
          resource :rating, only: :update do
            post :submit
            post :reopen
          end
        end
        resources :submitters, only: :index
        resources :schedules, only: %i[index show create update destroy] do
          resources :schedule_rails, path: "rails", only: %i[index show create update destroy] do
            resources :schedule_items, path: "items", only: %i[index show create update destroy] do
              post :move, on: :member
            end
          end
        end
      end
    end
  end

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  get "service-worker.js" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Defines the root path route ("/")
  # root "posts#index"
end
