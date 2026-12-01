class CaptureStepsController < ApplicationController
  allow_unauthenticated_access
  before_action { redirect_to new_session_path, alert: "Sign in to replay captures." unless authenticated? }

  def create
    return head :not_found unless Dockets::Setting.pick(:demo_clock)
    return head :bad_request unless %w[previous next].include?(params[:step])

    Demo.new.step(params[:step])
    redirect_back_or_to root_path, status: :see_other
  end
end
