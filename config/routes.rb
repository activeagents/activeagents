Rails.application.routes.draw do
  resource :session, only: [ :new, :create, :destroy ]
  # Sign in with GitHub. The callback also completes Settings -> Connect GitHub.
  post "auth/github", to: "github_sessions#create", as: :github_session
  get "auth/github/callback", to: "github_sessions#callback", as: :github_callback
  post "auth/google", to: "google_sessions#create", as: :google_session
  get "auth/google/callback", to: "google_sessions#callback", as: :google_callback
  resource :settings, only: :show
  resource :github_identity, only: [ :create, :destroy ], path: "settings/github"
  resource :google_identity, only: [ :create, :destroy ], path: "settings/google"
  resource :password_link, only: :create, path: "settings/password_link"
  resource :registration, only: [ :new, :create ]
  resource :workspace_invitation, only: [ :show, :create ]
  resource :workspace, only: [ :show, :update ] do
    resources :members, only: [ :index, :update, :destroy ], controller: "workspace_members"
    # Named apart from the singular workspace_invitation (the acceptance page).
    resources :teammate_invitations, path: "invitations", only: [ :create, :destroy ] do
      post :resend, on: :member
    end
  end
  resource :newsletter_subscription, only: [ :create, :show, :update ]
  resources :passwords, param: :token, only: [ :new, :create, :edit, :update ]

  # Email verification
  get "verify_email", to: "email_verifications#show", as: :verify_email
  post "resend_verification", to: "email_verifications#create", as: :resend_verification

  # Onboarding flow
  get "pending_verification", to: "onboarding#pending_verification", as: :pending_verification
  get "verification_status", to: "onboarding#verification_status", as: :verification_status
  get "complete_profile", to: "onboarding#complete_profile", as: :complete_profile
  patch "complete_profile", to: "onboarding#update_profile"

  # Define your application routes per the DSL in https://guides.rubyonrails.org/routing.html

  # Reveal health status on /up that returns 200 if the app boots with no exceptions, otherwise 500.
  # Can be used by load balancers and uptime monitors to verify that the app is live.
  get "up" => "rails/health#show", as: :rails_health_check

  # Render dynamic PWA files from app/views/pwa/* (remember to link manifest in application.html.erb)
  # get "manifest" => "rails/pwa#manifest", as: :pwa_manifest
  # get "service-worker" => "rails/pwa#service_worker", as: :pwa_service_worker

  # Landing page
  root to: "pages#home"
  get "pricing", to: "pages#pricing"
  get "privacy", to: "pages#privacy"
  get "terms", to: "pages#terms"

  # The dashboard itself: agents, runs, conversations, evaluations, traces,
  # metrics, sandboxes and recordings all come from the actionagent gem's
  # engine, configured for this platform in
  # config/initializers/action_agent.rb. Its own /api routes live under the
  # mount (/dashboard/api/...).
  # Named :dashboard so the app's existing dashboard_path links keep working.
  mount ActionAgent::Engine => "/dashboard", as: :dashboard

  # Plans
  resources :plans, only: [ :index ]

  # Private plan offers (PlanOffer): /plan_offer?token=...
  resource :plan_offer, only: [ :show, :create ]

  # Subscriptions
  resources :subscriptions, only: [ :index, :destroy ] do
    collection do
      post :checkout
      post :billing_portal
      patch :change_plan
      post :resume
    end
  end

  # Founders Edition of Enterprise, by private link (see FounderOffer)
  get "founders/:token", to: "founder_offers#show", as: :founder_offer
  post "founders/:token/checkout", to: "founder_offers#checkout", as: :founder_offer_checkout

  # Admin dashboard
  namespace :admin do
    resources :pilots, only: :index
    resources :pilot_invitations, only: :create do
      post :deliver, on: :member
      post :revoke, on: :member
    end
    resources :pro_access_grants, only: [ :create, :destroy ]
    resources :spaces, only: [ :index, :show ] do
      member do
        post :terminate
        get :logs
      end
    end

    root to: "spaces#index"
  end

  # MCP service — the account's agents presented as an authenticated MCP
  # server (tools + agent:// resources) over Streamable HTTP JSON-RPC.
  # Authenticated with a platform API key (Settings -> API Keys).
  #
  # The engine serves the same controller under its mount; this keeps the
  # documented root-level endpoint clients are already configured against.
  post "mcp", to: "action_agent/api/mcp#create"

  # Telemetry ingestion — the activeagent gem's telemetry reporter POSTs
  # batched traces here (Configuration::DEFAULT_ENDPOINT is
  # https://api.activeagents.ai/v1/traces). Authenticated with the
  # account's telemetry API key (Bearer token).
  #
  # Evaluation reports an application ran itself arrive the same way, from
  # ActiveAgent::Evals::Publisher (its DEFAULT_ENDPOINT is /v1/evaluations).
  scope module: :api do
    namespace :v1 do
      resources :traces, only: [ :create ]
      resources :evaluations, only: [ :create ]
    end
  end

  # API endpoints this platform owns. Everything the dashboard reads is
  # served by the engine under its mount.
  namespace :api do
    # The landing page's session-replay demo records anonymous visitors here
    # (Api::SessionRecordingsController); playback and everything else about
    # recordings is the engine's, under its mount.
    resources :session_recordings, only: [] do
      member do
        post :record_action
        post :complete, action: :complete_session
      end
      collection do
        post :start_user_session
      end
    end

    # Plan usage and limits — billing, so ours.
    resource :usage, only: [ :show ], controller: "usage" do
      post :check
    end

    # Sandbox-mode endpoints (only available inside sandbox containers).
    namespace :sandbox do
      get :status, to: "runs#status"
      resources :runs, only: [ :index, :show, :create ]
    end

    # Ragents benchmark results — accepts POSTed JSON from bin/bench.
    resources :benchmarks, only: [ :index, :create ] do
      collection do
        post :run
      end
    end

    namespace :v1 do
      resources :plans, only: [ :index ]
      # Aliases of POST /v1/traces and /v1/evaluations for clients configured
      # with an /api prefix.
      resources :traces, only: [ :create ]
      resources :evaluations, only: [ :create ]
    end
  end
end
