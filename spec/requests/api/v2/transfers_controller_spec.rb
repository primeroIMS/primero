# frozen_string_literal: true

require 'rails_helper'

describe Api::V2::TransfersController, type: :request do
  include ActiveJob::TestHelper
  before do
    clean_data(Alert, User, Role, PrimeroModule, UserGroup, Child, Transition, Agency)

    @primero_module = PrimeroModule.new(name: 'CP')
    @primero_module.save(validate: false)
    @permission_transfer_case = Permission.new(
      resource: Permission::CASE,
      actions: [
        Permission::READ, Permission::WRITE, Permission::CREATE,
        Permission::TRANSFER, Permission::RECEIVE_TRANSFER
      ]
    )
    @permission_accept_or_reject_transfer = Permission.new(
      resource: Permission::CASE,
      actions: [
        Permission::READ, Permission::WRITE, Permission::CREATE,
        Permission::ACCEPT_OR_REJECT_TRANSFER, Permission::RECEIVE_TRANSFER
      ]
    )
    @role = Role.new(permissions: [@permission_transfer_case], primero_modules: [@primero_module])
    @role.save(validate: false)
    @role_accept_or_reject = Role.new(
      permissions: [@permission_accept_or_reject_transfer],
      primero_modules: [@primero_module],
      group_permission: Permission::GROUP
    )
    @role_accept_or_reject.save(validate: false)

    @system_role = Role.new(
      permissions: [@permission_transfer_case], primero_modules: [@primero_module], user_category: Role::CATEGORY_SYSTEM
    )
    @system_role.save(validate: false)

    @maintenance_role = Role.new(
      permissions: [@permission_transfer_case], primero_modules: [@primero_module], user_category: Role::CATEGORY_MAINTENANCE
    )
    @maintenance_role.save(validate: false)

    @group1 = UserGroup.create!(name: 'Group1')
    @user1 = User.new(user_name: 'user1', role: @role, user_groups: [@group1])
    @user1.save(validate: false)
    @group2 = UserGroup.create!(name: 'Group2')
    @user2 = User.new(user_name: 'user2', role: @role, user_groups: [@group2])
    @user2.save(validate: false)
    @user3 = User.new(user_name: 'user3', role: @role_accept_or_reject, user_groups: [@group2])
    @user3.save(validate: false)
    @user4 = User.new(user_name: 'user4', role: @system_role, user_groups: [@group1])
    @user4.save(validate: false)
    @user5 = User.new(user_name: 'user5', role: @maintenance_role, user_groups: [@group2])
    @user5.save(validate: false)
    @case = Child.create(
      data: {
        name: 'Test', owned_by: 'user1',
        disclosure_other_orgs: true, consent_for_services: true,
        module_id: @primero_module.unique_id
      }
    )
  end

  let(:json) { JSON.parse(response.body) }
  let(:audit_params) { enqueued_jobs.find { |job| job[:job] == AuditLogJob }[:args].first }

  describe 'GET /api/v2/case/:id/transfers' do
    before :each do
      @transfer1 = Transfer.create!(transitioned_by: 'user1', transitioned_to: 'user2', record: @case)
    end

    it 'lists the transfers for a case' do
      sign_in(@user2)
      get "/api/v2/cases/#{@case.id}/transfers"

      expect(response).to have_http_status(200)
      expect(json['data'].size).to eq(1)
      expect(json['data'][0]['record_id']).to eq(@case.id.to_s)
      expect(json['data'][0]['transitioned_to']).to eq('user2')
      expect(json['data'][0]['transitioned_by']).to eq('user1')
      expect(json['data'][0]['user_can_accept_or_reject']).to eq(true)

      expect(audit_params['action']).to eq('show_transfers')
    end

    it "get a forbidden message if the user doesn't have view permission" do
      login_for_test(permissions: [])
      get "/api/v2/cases/#{@case.id}/transfers"

      expect(response).to have_http_status(403)
      expect(json['errors'][0]['status']).to eq(403)
      expect(json['errors'][0]['resource']).to eq("/api/v2/cases/#{@case.id}/transfers")
      expect(json['errors'][0]['message']).to eq('Forbidden')
    end

    it 'does not advertise acceptance to a recipient without receive_transfer permission' do
      set_case_permissions(@user2, [Permission::READ])
      sign_in(@user2)

      get "/api/v2/cases/#{@case.id}/transfers"

      expect(response).to have_http_status(200)
      expect(json['data'][0]['user_can_accept_or_reject']).to eq(false)
    end

    describe 'when the user is not the recipient' do
      it 'cannot accept or reject the transfer' do
        sign_in(@user1)
        get "/api/v2/cases/#{@case.id}/transfers"

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(1)
        expect(json['data'][0]['record_id']).to eq(@case.id.to_s)
        expect(json['data'][0]['transitioned_to']).to eq('user2')
        expect(json['data'][0]['transitioned_by']).to eq('user1')
        expect(json['data'][0]['user_can_accept_or_reject']).to eq(false)
      end

      it 'can accept or reject the transfer on behalf of another user when accept_or_reject_transfer permission' do
        sign_in(@user3)
        get "/api/v2/cases/#{@case.id}/transfers"

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(1)
        expect(json['data'][0]['record_id']).to eq(@case.id.to_s)
        expect(json['data'][0]['transitioned_to']).to eq('user2')
        expect(json['data'][0]['transitioned_by']).to eq('user1')
        expect(json['data'][0]['user_can_accept_or_reject']).to eq(true)
      end
    end
  end

  describe 'POST /api/v2/case/:id/transfers' do
    it 'initiates a transfer of a the record to the target user' do
      sign_in(@user1)
      params = { data: { transitioned_to: 'user2', notes: 'Test Notes' } }
      post("/api/v2/cases/#{@case.id}/transfers", params:)

      expect(response).to have_http_status(200)
      expect(json['data']['record_id']).to eq(@case.id.to_s)
      expect(json['data']['status']).to eq(Transition::STATUS_INPROGRESS)
      expect(json['data']['transitioned_to']).to eq('user2')
      expect(json['data']['transitioned_by']).to eq('user1')
      expect(json['data']['notes']).to eq('Test Notes')

      expect(audit_params['action']).to eq('transfer')
    end

    it 'forbids creating a transfer on a case outside the user scope' do
      sign_in(@user2)

      post("/api/v2/cases/#{@case.id}/transfers", params: { data: { transitioned_to: 'user3' } })

      expect(response).to have_http_status(403)
      expect(@case.transfers).to be_empty
    end

    it 'forbids creating a transfer with only case read permission' do
      set_case_permissions(@user1, [Permission::READ])
      sign_in(@user1)

      post("/api/v2/cases/#{@case.id}/transfers", params: { data: { transitioned_to: 'user2' } })

      expect(response).to have_http_status(403)
      expect(@case.transfers).to be_empty
    end

    it 'forbids creating a transfer without case read permission' do
      set_case_permissions(@user1, [Permission::TRANSFER])
      sign_in(@user1)

      post("/api/v2/cases/#{@case.id}/transfers", params: { data: { transitioned_to: 'user2' } })

      expect(response).to have_http_status(403)
      expect(@case.transfers).to be_empty
    end

    it "get a forbidden message if the user doesn't have transfer permission" do
      login_for_test
      params = { data: { transitioned_to: 'user2', notes: 'Test Notes' } }
      post("/api/v2/cases/#{@case.id}/transfers", params:)

      expect(response).to have_http_status(403)
      expect(json['errors'][0]['status']).to eq(403)
      expect(json['errors'][0]['resource']).to eq("/api/v2/cases/#{@case.id}/transfers")
      expect(json['errors'][0]['message']).to eq('Forbidden')
    end
  end

  describe 'POST /api/v2/case/:id/transfers with a pending transition' do
    it 'returns 403 and does not transfer the record' do
      @case.update_column(:data, @case.data.merge('referred_users_pending' => %w[user1]))

      sign_in(@user1)
      post("/api/v2/cases/#{@case.id}/transfers", params: { data: { transitioned_to: 'user2' } })

      expect(response).to have_http_status(403)
      expect(@case.transitions.where(type: 'Transfer')).to be_empty
    end
  end

  describe 'POST /api/v2/case/transfers' do
    before :each do
      @case2 = Child.create(
        data: {
          name: 'Test2', owned_by: 'user1',
          disclosure_other_orgs: true, consent_for_services: true,
          module_id: @primero_module.unique_id
        }
      )
    end

    it 'transfer multiple records to the target user' do
      sign_in(@user1)
      params = { data: { ids: [@case.id, @case2.id], transitioned_to: 'user2', notes: 'Test Notes' } }
      post('/api/v2/cases/transfers', params:)

      expect(response).to have_http_status(200)
      expect(json['data'].size).to eq(2)
      expect(json['data'][0]['record_id']).to eq(@case.id.to_s)
      expect(json['data'][0]['transitioned_to']).to eq('user2')
      expect(json['data'][0]['transitioned_by']).to eq('user1')
      expect(json['data'][0]['status']).to eq(Transition::STATUS_INPROGRESS)
      expect(json['data'][1]['record_id']).to eq(@case2.id.to_s)
      expect(json['data'][1]['transitioned_to']).to eq('user2')
      expect(json['data'][1]['transitioned_by']).to eq('user1')
      expect(json['data'][1]['status']).to eq(Transition::STATUS_INPROGRESS)

      expect(audit_params['action']).to eq('bulk_transfer')
    end

    it 'forbids bulk transfers with only case read permission' do
      set_case_permissions(@user1, [Permission::READ])
      sign_in(@user1)

      post('/api/v2/cases/transfers', params: { data: { ids: [@case.id, @case2.id], transitioned_to: 'user2' } })

      expect(response).to have_http_status(403)
      expect(@case.transfers).to be_empty
      expect(@case2.transfers).to be_empty
    end

    it 'forbids bulk transfers without case read permission' do
      set_case_permissions(@user1, [Permission::TRANSFER])
      sign_in(@user1)

      post('/api/v2/cases/transfers', params: { data: { ids: [@case.id, @case2.id], transitioned_to: 'user2' } })

      expect(response).to have_http_status(403)
      expect(@case.transfers).to be_empty
      expect(@case2.transfers).to be_empty
    end

    it 'excludes the records where the user has a pending transfer' do
      role_group = Role.new(
        permissions: [@permission_transfer_case], primero_modules: [@primero_module],
        group_permission: Permission::GROUP
      )
      role_group.save(validate: false)
      user6 = User.new(user_name: 'user6', role: role_group, user_groups: [@group1])
      user6.save(validate: false)
      Transfer.create!(transitioned_by: 'user1', transitioned_to: 'user6', record: @case)

      sign_in(user6)
      params = { data: { ids: [@case.id, @case2.id], transitioned_to: 'user2', notes: 'Test Notes' } }
      post('/api/v2/cases/transfers', params:)

      expect(response).to have_http_status(200)
      expect(json['data'].map { |transition| transition['record_id'] }).to eq([@case2.id.to_s])
      expect(@case.transfers.where(transitioned_to: 'user2')).to be_empty
    end
  end

  describe 'PATCH /api/v2/cases/:id/transfers/:transfer_id' do
    before :each do
      @now = DateTime.parse('2020-10-05T04:05:06')
      DateTime.stub(:now).and_return(@now)
      @transfer1 = Transfer.create!(transitioned_by: 'user1', transitioned_to: 'user2', record: @case)
    end

    it 'accepts this transfer' do
      sign_in(@user2)
      params = {
        data: {
          status: 'accepted'
        }
      }
      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params:)

      expect(response).to have_http_status(200)
      expect(json['data']['status']).to eq(Transition::STATUS_ACCEPTED)
      expect(json['data']['record_id']).to eq(@case.id.to_s)
      expect(json['data']['transitioned_to']).to eq('user2')
      expect(json['data']['transitioned_by']).to eq('user1')
      expect(json['data']['responded_at']).to eq(@now.in_time_zone.as_json)

      expect(audit_params['action']).to eq("transfer_#{Transition::STATUS_ACCEPTED}")

      @case.reload
      expect(@case.owned_by).to eq('user2')
    end

    it 'rejects this transfer' do
      sign_in(@user2)
      params = {
        data: {
          status: 'rejected'
        }
      }
      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params:)

      expect(response).to have_http_status(200)
      expect(json['data']['status']).to eq(Transition::STATUS_REJECTED)
      expect(json['data']['record_id']).to eq(@case.id.to_s)
      expect(json['data']['transitioned_to']).to eq('user2')
      expect(json['data']['transitioned_by']).to eq('user1')
      expect(json['data']['responded_at']).to eq(@now.in_time_zone.as_json)

      expect(audit_params['action']).to eq("transfer_#{Transition::STATUS_REJECTED}")

      @case.reload
      expect(@case.owned_by).to eq('user1')
      expect(@case.assigned_user_names).not_to include('user2')
    end

    it 'revokes this transfer' do
      set_case_permissions(@user1, [Permission::READ, Permission::REMOVE_ASSIGNED_USERS])
      sign_in(@user1)
      params = {
        data: {
          status: 'revoked'
        }
      }
      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params:)

      expect(response).to have_http_status(200)
      expect(json['data']['status']).to eq(Transition::STATUS_REVOKED)
      expect(json['data']['record_id']).to eq(@case.id.to_s)
      expect(json['data']['transitioned_to']).to eq('user2')
      expect(json['data']['transitioned_by']).to eq('user1')
      expect(json['data']['responded_at']).to be_nil
      expect(audit_params['action']).to eq("transfer_#{Transition::STATUS_REVOKED}")

      @case.reload
      expect(@case.owned_by).to eq('user1')
      expect(@case.assigned_user_names).not_to include('user2')
    end

    [Transition::STATUS_ACCEPTED, Transition::STATUS_REJECTED].each do |status|
      it "forbids #{status} by a recipient without receive_transfer" do
        set_case_permissions(@user2, [Permission::READ, Permission::ACCEPT_OR_REJECT_TRANSFER])
        sign_in(@user2)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end

      it "forbids #{status} by a teammate without accept_or_reject_transfer" do
        set_case_permissions(@user3, [Permission::READ, Permission::RECEIVE_TRANSFER], Permission::GROUP)
        sign_in(@user3)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end

      it "allows #{status} on behalf of a managed recipient" do
        sign_in(@user3)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(200)
        expect(@transfer1.reload.status).to eq(status)
      end

      it "forbids #{status} on behalf of a recipient outside the user's team" do
        @user3.user_groups = [@group1]
        sign_in(@user3)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end
    end

    it 'forbids revocation by the owner without remove_assigned_users' do
      sign_in(@user1)

      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: 'revoked' } })

      expect(response).to have_http_status(403)
      expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
    end

    it 'forbids revocation by the former owner after case ownership changes' do
      @case.update!(owned_by: 'user3', assigned_user_names: %w[user1 user2])
      set_case_permissions(@user1, [Permission::READ, Permission::REMOVE_ASSIGNED_USERS])
      sign_in(@user1)

      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: 'revoked' } })

      expect(response).to have_http_status(403)
      expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
    end

    it 'allows revocation by the current owner after case ownership changes' do
      @case.update!(owned_by: 'user3')
      set_case_permissions(@user3, [Permission::READ, Permission::REMOVE_ASSIGNED_USERS])
      sign_in(@user3)

      patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: 'revoked' } })

      expect(response).to have_http_status(200)
      expect(@transfer1.reload.status).to eq(Transition::STATUS_REVOKED)
    end

    [Permission::SELF, Permission::GROUP, Permission::AGENCY, Permission::ALL].each do |scope|
      it "allows revocation with #{scope} scope when the user owns or supervises the owner" do
        @user3.user_groups = [@group1] if scope == Permission::GROUP
        if scope == Permission::AGENCY
          agency = Agency.create!(name: 'Agency One', agency_code: 'agency1')
          [@user1, @user3].each { |user| user.update_columns(agency_id: agency.id) }
          @case.update_associated_user_agencies
          @case.save!
        end
        user = scope == Permission::SELF ? @user1 : @user3
        set_case_permissions(user, [Permission::READ, Permission::REMOVE_ASSIGNED_USERS], scope)
        sign_in(user)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: 'revoked' } })

        expect(response).to have_http_status(200)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_REVOKED)
      end
    end

    [Permission::SELF, Permission::GROUP, Permission::AGENCY].each do |scope|
      it "forbids revocation with #{scope} scope when access comes only from the recipient" do
        if scope == Permission::AGENCY
          agency1 = Agency.create!(name: 'Agency One', agency_code: 'agency1')
          agency2 = Agency.create!(name: 'Agency Two', agency_code: 'agency2')
          @user1.update_columns(agency_id: agency1.id)
          [@user2, @user3].each { |user| user.update_columns(agency_id: agency2.id) }
          @case.update_associated_user_agencies
          @case.save!
        end
        user = scope == Permission::SELF ? @user2 : @user3
        set_case_permissions(user, [Permission::READ, Permission::REMOVE_ASSIGNED_USERS], scope)
        sign_in(user)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: 'revoked' } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end
    end

    [Transition::STATUS_ACCEPTED, Transition::STATUS_REJECTED, Transition::STATUS_REVOKED].each do |status|
      it "forbids #{status} on a case outside the user scope" do
        @user3.user_groups = [UserGroup.create!(name: 'Unrelated group')]
        set_case_permissions(
          @user3,
          [Permission::READ, Permission::ACCEPT_OR_REJECT_TRANSFER, Permission::REMOVE_ASSIGNED_USERS],
          Permission::GROUP
        )
        sign_in(@user3)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end

      it "forbids #{status} without case read permission even with action permissions" do
        set_case_permissions(
          @user3,
          [Permission::RECEIVE_TRANSFER, Permission::ACCEPT_OR_REJECT_TRANSFER, Permission::REMOVE_ASSIGNED_USERS],
          Permission::ALL
        )
        sign_in(@user3)

        patch("/api/v2/cases/#{@case.id}/transfers/#{@transfer1.id}", params: { data: { status: } })

        expect(response).to have_http_status(403)
        expect(@transfer1.reload.status).to eq(Transition::STATUS_INPROGRESS)
      end
    end

    it 'cant accept a transfer for a record a user cannot access' do
      group = UserGroup.create!(name: 'GroupHacker')
      hacker = User.new(user_name: 'hacker', role: @role_accept_or_reject, user_groups: [group])
      hacker.save(validate: false)
      case_owned_by_hacker = Child.create(
        data: {
          name: 'Test', owned_by: 'hacker',
          disclosure_other_orgs: true, consent_for_services: true,
          module_id: @primero_module.unique_id
        }
      )

      sign_in(hacker)
      params = {
        data: {
          status: 'accepted'
        }
      }
      patch("/api/v2/cases/#{case_owned_by_hacker.id}/transfers/#{@transfer1.id}", params:)

      expect(response).to have_http_status(404)
    end
  end

  def set_case_permissions(user, actions, scope = Permission::SELF)
    role = Role.new(
      permissions: [Permission.new(resource: Permission::CASE, actions:)],
      primero_modules: [@primero_module], group_permission: scope
    )
    role.save(validate: false)
    user.role = role
    user.save(validate: false)
  end

  after do
    clear_enqueued_jobs
    clean_data(Alert, User, Role, PrimeroModule, UserGroup, Child, Transition, Agency)
  end
end
