Rails.application.routes.draw do
  root "showcase#index"
  get "trailers/:region/:seed/:index", to: "trailers#show", as: :trailer,
      constraints: { seed: /\d{1,20}/, index: /\d{1,9}/, format: /mp4|jpg/ }
  get "export", to: "exports#show", as: :export
  get "up" => "rails/health#show", as: :rails_health_check
end
