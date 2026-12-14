# frozen_string_literal: true

# API for managing transfers
class Api::V2::TransfersController < Api::V2::RecordResourceController
  include Api::V2::Concerns::PendingTransitionRestriction

  def index
    authorize! :read, @record
    @transitions = @record.transfers
    render 'api/v2/transitions/index'
  end

  def create
    authorize! :read, @record
    authorize! :transfer, @record
    authorize_pending_transition!(@record)
    @transition = transfer(@record)
    updates_for_record(@record)
    render 'api/v2/transitions/create'
  end

  def create_bulk
    authorize_all!(:read, @records)
    authorize_all!(:transfer, @records)
    @transitions = @records.map { |record| transfer(record) }
    updates_for_records(@records)
    render 'api/v2/transitions/create_bulk'
  end

  def update
    authorize! :read, @record
    @transition = @record.transfers.find(params[:id])
    authorize! params[:data][:status] == Transition::STATUS_REVOKED ? :destroy : :update, @transition
    accept_or_reject!(params[:data][:status], @transition)
    updates_for_record(@transition.record)
    render 'api/v2/transitions/update'
  end

  def index_action_message
    'show_transfers'
  end

  def create_action_message
    'transfer'
  end

  def update_action_message
    "transfer_#{params[:data][:status]}"
  end

  def create_bulk_record_resource
    'bulk_transfer'
  end

  private

  def find_records
    super

    @records = @records.reject { |record| record.pending_transition_for?(current_user) }
  end

  def transfer(record)
    permitted = params.require(:data).permit(
      :transitioned_to, :transitioned_to_remote, :transitioned_to_agency,
      :remote, :type_of_export, :notes,
      :consent_overridden, :consent_individual_transfer
    )
    transfer = Transfer.new(permitted)
    transfer.transitioned_by = current_user.user_name
    transfer.record = record
    transfer.save! && transfer
  end

  def accept_or_reject!(requested_status, transition)
    return if requested_status == transition.status

    case requested_status
    when Transition::STATUS_ACCEPTED
      transition.accept!(current_user)
    when Transition::STATUS_REVOKED
      transition.revoke!(current_user)
    when Transition::STATUS_REJECTED
      transition.rejected_reason = params[:data][:rejected_reason]
      transition.reject!(current_user)
    end
  end
end
