Rails.application.routes.draw do
  resource :session, only: %i[ new create destroy ]
  resource :registration, only: %i[ new create ]

  resources :users, only: :index
  delete "users" => "users#destroy"
  namespace :users do
    resource :block, only: %i[ create destroy ]
  end

  resource :chat, only: :destroy do
    scope module: :chats do
      resources :messages, only: :create
      resource :table_filter, only: :destroy
    end
  end

  get "up" => "rails/health#show", as: :rails_health_check

  root "users#index"
end
