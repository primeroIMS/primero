# frozen_string_literal: true

require 'rails_helper'

describe Api::V2::UsersController, type: :request do
  include ActiveJob::TestHelper

  before :each do
    clean_data(
      FormSection, Alert, User, Role, PrimeroModule, Agency, PrimeroProgram,
      IdentityProvider, CodeOfConduct, UserGroup, AuditLog
    )

    SystemSettings.stub(:current).and_return(
      SystemSettings.new(
        primary_age_range: 'primero',
        age_ranges: {
          primero: [0..5, 6..11, 12..17, 18..AgeRange::MAX],
          unhcr: [0..4, 5..11, 12..17, 18..59, 60..AgeRange::MAX]
        }
      )
    )

    @program = PrimeroProgram.create!(
      unique_id: 'primeroprogram-primero',
      name: 'Primero',
      description: 'Default Primero Program'
    )

    @form1 = FormSection.create!(name: 'form1')
    @form2 = FormSection.create!(name: 'form2')

    @cp = PrimeroModule.create!(
      unique_id: 'primeromodule-cp',
      name: 'CP',
      description: 'Child Protection',
      associated_record_types: %w[case tracing_request incident],
      primero_program: @program,
      form_sections: [@form1]
    )

    @gbv = PrimeroModule.create!(
      unique_id: 'primeromodule-gbv',
      name: 'GBV',
      description: 'Gender Based Violence',
      associated_record_types: %w[case incident],
      primero_program: @program,
      form_sections: [@form2]
    )

    @role_manage_user = Role.new_with_properties(
      name: 'Role Manage User',
      unique_id: 'role-manage-user',
      permissions: [
        Permission.new(
          resource: Permission::USER,
          actions: [Permission::MANAGE]
        )
      ],
      module_unique_ids: [@cp.unique_id],
      form_section_read_write: { @form1.unique_id => 'r', @form2.unique_id => 'r' }
    )
    @role_manage_user.save!

    @super_user_permissions = [
      Permission.new(resource: Permission::CASE, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::REPORT, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::INCIDENT, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE])
    ]

    @admin_user_permissions = [
      Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
      Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE])
    ]

    @super_role = Role.new_with_properties(
      name: 'Super Role',
      unique_id: 'super-role',
      permissions: @super_user_permissions,
      group_permission: Permission::ALL,
      module_unique_ids: [@cp.unique_id],
      form_section_read_write: { @form1.unique_id => 'r', @form2.unique_id => 'r' }
    )
    @super_role.save!

    @admin_role = Role.new_with_properties(
      name: 'Admin Role',
      unique_id: 'admin-role',
      permissions: @admin_user_permissions,
      group_permission: Permission::ADMIN_ONLY,
      module_unique_ids: [@cp.unique_id],
      form_section_read_write: { @form1.unique_id => 'r', @form2.unique_id => 'r' }
    )
    @admin_role.save!

    @role = Role.new_with_properties(
      name: 'Test Role 1',
      unique_id: 'test-role-1',
      permissions: [
        Permission.new(
          resource: Permission::CASE,
          actions: [Permission::MANAGE]
        ),
        Permission.new(
          resource: Permission::USER,
          actions: [Permission::READ]
        )
      ],
      group_permission: Permission::SELF,
      module_unique_ids: [@cp.unique_id],
      form_section_read_write: { @form1.unique_id => 'r', @form2.unique_id => 'r' }
    )

    @role_gbv = Role.new_with_properties(
      name: 'Test Role 2',
      unique_id: 'test-role-2',
      permissions: [
        Permission.new(
          resource: Permission::CASE,
          actions: [Permission::READ]
        ),
        Permission.new(
          resource: Permission::USER,
          actions: [Permission::READ]
        )
      ],
      group_permission: Permission::SELF,
      module_unique_ids: [@gbv.unique_id],
      form_section_read_write: { @form1.unique_id => 'r', @form2.unique_id => 'r' }
    )
    @role_gbv.save!

    @agency_a = Agency.create!(name: 'Agency 1', agency_code: 'agency1', logo_icon: logo,
                               logo_full: logo)
    @agency_b = Agency.create!(name: 'Agency 2', agency_code: 'agency2')
    @agency_c = Agency.create!(name: 'Agency 3', agency_code: 'agency3')

    @user_group_a = UserGroup.create!(unique_id: 'user-group-1', name: 'user group 1')
    @user_group_b = UserGroup.create!(unique_id: 'user-group-2', name: 'user group 2')
    @user_group_c = UserGroup.create!(unique_id: 'user-group-3', name: 'user group 3')

    @identity_provider_a = IdentityProvider.create!(
      name: 'primero_1',
      unique_id: 'primeroims_1',
      provider_type: 'b2c_1',
      configuration: {
        client_id: '123_1',
        issuer: 'https://primeroims_1.org',
        verification_url: 'https://primeroims_1.org/verify'
      }
    )

    @identity_provider_b = IdentityProvider.create!(
      name: 'primero_2',
      unique_id: 'primeroims_2',
      provider_type: 'b2c_2',
      configuration: {
        client_id: '123_2',
        issuer: 'https://primeroims_2.org',
        verification_url: 'https://primeroims_2.org/verify'
      }
    )

    @user_a = User.create!(
      full_name: 'Test User 1',
      user_name: 'test_user_1',
      password: 'a12345678',
      password_confirmation: 'a12345678',
      email: 'test_user_1@localhost.com',
      agency_id: @agency_a.id,
      role: @role,
      identity_provider_id: @identity_provider_a.id,
      agency_office: 'my office 1',
      locale: 'en',
      services: ['service1'],
      user_groups: [@user_group_a]
    )

    @user_b = User.create!(
      full_name: 'Test User 2',
      user_name: 'test_user_2',
      password: 'b12345678',
      password_confirmation: 'b12345678',
      email: 'test_user_2@localhost.com',
      agency_id: @agency_a.id,
      role: @role,
      identity_provider_id: @identity_provider_a.id
    )

    @user_c = User.create!(
      full_name: 'Test User 3',
      user_name: 'test_user_3',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'test@localhost.com',
      agency_id: @agency_b.id,
      user_groups: [@user_group_b],
      role: @role
    )

    @user_d = User.create!(
      full_name: 'Test User 4',
      user_name: 'test_user_4',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'test_4@localhost.com',
      agency_id: @agency_b.id,
      role: @role_manage_user,
      identity_provider_id: @identity_provider_a.id
    )

    @user_gbv = User.create!(
      full_name: 'Test User GBV',
      user_name: 'test_user_gbv',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'test_5@localhost.com',
      agency_id: @agency_c.id,
      role: @role_gbv,
      identity_provider_id: @identity_provider_a.id
    )

    @admin_user_a = User.create!(
      full_name: 'Admin User A',
      user_name: 'admin_user_a',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'adminusera@localhost.com',
      agency_id: @agency_a.id,
      role: @admin_role
    )

    @admin_user_b = User.create!(
      full_name: 'Admin User B',
      user_name: 'admin_user_b',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'adminuserb@localhost.com',
      agency_id: @agency_a.id,
      user_groups: [@user_group_b],
      role: @admin_role
    )

    @super_user = User.create!(
      full_name: 'Super user',
      user_name: 'super_user',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'superuser@localhost.com',
      agency_id: @agency_a.id,
      role: @super_role
    )

    @code_of_conduct = CodeOfConduct.create!(
      title: 'Code of conduct test',
      content: 'Some content',
      created_by: 'test_user',
      created_on: DateTime.now
    )

    @role_agency_admin = Role.create_or_update!(
      {
        unique_id: 'role-admin',
        name: 'Agency Admin',
        group_permission: 'group',
        is_manager: true,
        permissions: {
          role: %w[
            read
            assign
          ],
          user: %w[
            agency_read
            create
            write
            manage
          ],
          user_group: %w[
            read
            create
            write
            assign
          ],
          objects: {
            role: %w[
              test-role-2
            ]
          }
        },
        module_unique_ids: [
          'primeromodule-cp'
        ]
      }
    )

    @admin_user_c = User.create!(
      full_name: 'Admin User C',
      user_name: 'admin_user_c',
      password: 'c12345678',
      password_confirmation: 'c12345678',
      email: 'adminuserc@localhost.com',
      agency_id: @agency_c.id,
      user_groups: [@user_group_c],
      role: @role_agency_admin
    )
  end

  let!(:audit_log) do
    AuditLog.create(
      user: @user_a, record_type: 'User', action: 'login', timestamp: DateTime.new(2015, 10, 23, 14, 54, 55)
    )
  end
  let!(:audit_log2) do
    AuditLog.create(
      user: @user_a, action: 'show', record_type: 'Child', timestamp: DateTime.new(2015, 10, 23, 14, 54, 55)
    )
  end
  let!(:audit_log3) do
    AuditLog.create(
      user: @user_a, action: 'update', record_type: 'Child', timestamp: DateTime.new(2015, 10, 23, 14, 54, 55)
    )
  end

  let(:json) { JSON.parse(response.body) }

  describe 'GET /api/v2/users' do
    context 'when current_user is a super user' do
      it 'list the users' do
        login_for_test(permissions: @super_user_permissions)

        get '/api/v2/users'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(9)
        expect(json['data'].map { |user| user['identity_provider_unique_id'] }.compact).to eq(
          [@identity_provider_a.unique_id, @identity_provider_a.unique_id, @identity_provider_a.unique_id,
           @identity_provider_a.unique_id]
        )
      end

      it 'list the users of a specific agency' do
        login_for_test(permissions: @super_user_permissions)

        get "/api/v2/users?agency[]=#{@agency_a.id}"

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(5)
      end

      it 'return modules, agencies, permissions, filters, headers for the extended version' do
        login_for_test(permissions: @super_user_permissions)

        get '/api/v2/users?extended=true'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(9)
        expect(json['data'][1]['agency_id']).to eq(@agency_a.id)
        expect(json['data'][1]['filters']).not_to be_nil
        expect(json['data'][1]['permissions']).not_to be_nil
        expect(json['data'][1]['list_headers']).not_to be_nil
        expect(json['data'][1]['permitted_form_unique_ids']).not_to be_nil
        expect(json['data'][1]['permitted_form'].present?).to be_truthy
        expect(json['data'][1]['agency_logo_full']).not_to be_nil
        expect(json['data'][1]['agency_logo_icon']).not_to be_nil
        expect(json['data'][1]['agency_name']).to eq(@agency_a.name)
        expect(json['data'][1]['agency_unique_id']).to eq(@agency_a.unique_id)
        expect(json['metadata']['total_enabled']).to eq(9)
      end
    end

    context 'when current_user is admin' do
      it 'list the users who are not super users' do
        login_for_test(permissions: @admin_user_permissions, group_permission: Permission::ADMIN_ONLY)

        get '/api/v2/users'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(8)
        expect(json['data'].map { |user| user['user_name'] }).to match_array(
          %w[test_user_1 test_user_2 test_user_3 admin_user_a admin_user_b test_user_4 admin_user_c test_user_gbv]
        )
        expect(json['data'].map { |user| user['identity_provider_unique_id'] }.compact).to eq(
          [@identity_provider_a.unique_id, @identity_provider_a.unique_id, @identity_provider_a.unique_id,
           @identity_provider_a.unique_id]
        )
      end
    end

    context 'when current_user has agency_read permission' do
      it 'list non-admin users who are in the same agency of the current_user' do
        login_for_test(
          permissions: [
            Permission.new(resource: Permission::USER, actions: [Permission::AGENCY_READ, Permission::READ])
          ],
          agency_id: @agency_a.id
        )

        get '/api/v2/users'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(2)
        expect(json['data'].map { |user| user['user_name'] }).to match_array(%w[test_user_1 test_user_2])
        expect(json['data'].map { |user| user['identity_provider_unique_id'] }.compact).to eq(
          [@identity_provider_a.unique_id, @identity_provider_a.unique_id]
        )
        expect(json['metadata']['total_enabled']).to eq(9)
      end
    end

    context 'when current_user has group permission' do
      it 'list non-admin users who are in the same user group of the current_user' do
        login_for_test(
          permissions: [
            Permission.new(resource: Permission::USER, actions: [Permission::READ])
          ],
          group_permission: Permission::GROUP,
          user_group_ids: [@user_group_b.id]
        )

        get '/api/v2/users'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(1)
        expect(json['data'].map { |user| user['user_name'] }).to match_array(%w[test_user_3])
      end
    end

    context 'when current_user has self permission' do
      it 'list the current user only' do
        sign_in(@user_c)

        get '/api/v2/users'

        expect(response).to have_http_status(200)
        expect(json['data'].size).to eq(1)
        expect(json['data'].map { |user| user['user_name'] }).to match_array(%w[test_user_3])
      end
    end

    it 'refuses unauthorized access' do
      # TODO: This fails because of an error in ability.rb check that file.
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::CASE, actions: [])
        ],
        group_permission: Permission::SELF
      )

      get '/api/v2/users'

      expect(response).to have_http_status(403)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users')
    end

    it 'Searching by services and agency at the same time' do
      @user_a.update(services: ['test'])
      @role.update(
        permissions: [
          Permission.new(
            resource: Permission::CASE,
            actions: [Permission::MANAGE, Permission::RECEIVE_REFERRAL]
          )
        ]
      )
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::CASE, actions: [Permission::MANAGE])
        ]
      )

      params = {
        record_type: 'case',
        record_module_id: @cp.unique_id,
        service: 'test',
        agency: @agency_a.unique_id
      }

      get('/api/v2/users/refer-to', params:)

      expect(response).to have_http_status(200)
      expect(json['data'][0]['id']).to eq(@user_a.id)
      expect(json['data'][0]['user_name']).to eq(@user_a.user_name)
    end

    it 'Searching by username or full_name' do
      login_for_test(permissions: @admin_user_permissions, group_permission: Permission::ADMIN_ONLY)

      params = {
        query: 'Admin'
      }

      get('/api/v2/users', params:)

      expect(response).to have_http_status(200)
      expect(json['data'].count).to eq(3)
      expect(json['data'].map { |uz| uz['id'] }).to match_array([@admin_user_a.id, @admin_user_b.id, @admin_user_c.id])
    end

    it 'Searching by last_access' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::CASE, actions: [Permission::MANAGE])
        ]
      )

      params = { last_access: { 'from' => '2015-10-20T00:00:00Z', 'to' => '2015-10-25T23:59:59Z' },
                 disabled: { '0' => 'false' }, activity_stats: true }

      get('/api/v2/users', params:)

      expect(response).to have_http_status(200)
      expect(json['data'].count).to eq(1)
      expect(json['data'][0]['id']).to eq(@user_a.id)
    end
  end

  describe 'GET /api/v2/users/:id' do
    it 'fetches the correct user with code 200' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )
      get "/api/v2/users/#{@user_a.id}"

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_a.id)
      expect(json['data']['identity_provider_unique_id']).to eq(@identity_provider_a.unique_id)
      expect(json['data']['user_groups'].size).to eq(1)
      expect(json['data']['last_access']).to be_nil
      expect(json['data']['last_case_viewed']).to be_nil
      expect(json['data']['last_case_updated']).to be_nil
    end

    it 'fetches the correct user with code 200 when activity_stats is present' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )
      get "/api/v2/users/#{@user_a.id}?activity_stats=true"

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_a.id)
      expect(json['data']['identity_provider_unique_id']).to eq(@identity_provider_a.unique_id)
      expect(json['data']['user_groups'].size).to eq(1)
      expect(json['data']['last_access']).to eq(audit_log.timestamp.iso8601(3))
      expect(json['data']['last_case_viewed']).to eq(audit_log2.timestamp.iso8601(3))
      expect(json['data']['last_case_updated']).to eq(audit_log3.timestamp.iso8601(3))
    end

    it "returns 403 if user isn't authorized to access" do
      login_for_test
      get "/api/v2/users/#{@user_a.id}"

      expect(response).to have_http_status(403)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq("/api/v2/users/#{@user_a.id}")
    end

    it 'returns a 404 when trying to fetch a record with a non-existant id' do
      login_for_test
      get '/api/v2/users/thisdoesntexist'

      expect(response).to have_http_status(404)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users/thisdoesntexist')
    end
  end

  describe 'POST /api/v2/users' do
    let(:params) do
      {
        data: {
          full_name: 'Test User API',
          user_name: 'test_user_api',
          code: 'test/code',
          email: 'test_user_api@localhost.com',
          agency_id: @agency_a.id,
          role_unique_id: @role.unique_id,
          password_confirmation: 'a12345678',
          password: 'a12345678',
          user_group_unique_ids: ['user-group-1'],
          identity_provider_unique_id: @identity_provider_a.unique_id,
          location: 'TEST_LOCATION',
          phone: '867-5309',
          agency_office: 'TEST OFFICE'
        }
      }
    end

    it 'creates a new record with 200 and returns it as JSON' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::CREATE])
        ]
      )

      post '/api/v2/users', params:, as: :json

      expect(response).to have_http_status(200)
      expect(json['data']['id']).not_to be_nil
      expect(json['data']['user_name']).to eq(params[:data][:user_name])
      expect(json['data']['agency_id']).to eq(params[:data][:agency_id])
      expect(json['data']['role_unique_id']).to eq(params[:data][:role_unique_id])
      expect(json['data']['user_group_unique_ids']).to eq(params[:data][:user_group_unique_ids])
      expect(User.find_by(id: json['data']['id'])).not_to be_nil
      expect(json['data']['identity_provider_unique_id']).to eq(@identity_provider_a.unique_id)
      expect(json['metadata']['total_enabled']).to eq(10)
    end

    it 'filters sensitive information from logs' do
      allow(Rails.logger).to receive(:debug).and_return(nil)

      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::CREATE])
        ]
      )

      post '/api/v2/users', params:, as: :json

      expect(Rails.logger).to have_received(:debug).with(/\["email", "\[FILTERED\]"\]/).twice

      %w[encrypted_password location phone code full_name agency_office].each do |fp|
        expect(Rails.logger).to have_received(:debug).with(/\["#{fp}", "\[FILTERED\]"\]/)
      end
    end

    it "returns 403 if user isn't authorized to create records" do
      login_for_test

      params = {
        data: {
          full_name: 'Test User API',
          user_name: 'test_user_api',
          code: 'test/code',
          email: 'test_user_api@localhost.com',
          agency_id: @agency_a.id,
          role_unique_id: @role.id,
          password_confirmation: 'a12345678',
          password: 'a12345678'
        }
      }

      post('/api/v2/users', params:)

      expect(response).to have_http_status(403)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users')
    end

    it 'returns a 422 if the case record is invalid' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::CREATE])
        ]
      )
      params = {
        data: {
          id: @user_a.id,
          full_name: 'Test User 5',
          user_name: 'test_user_5',
          code: 'test/code',
          email: 'test_user_5@localhost.com',
          agency_id: @agency_a.id,
          role_unique_id: @role.unique_id,
          password: 'bad pw',
          password_confirmation: 'pad pw confirmation'
        }
      }
      post '/api/v2/users', params:, as: :json

      expect(response).to have_http_status(422)
      expect(json['errors'].size).to eq(2)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users')
      expect(json['errors'].map { |e| e['detail'] }).to contain_exactly('password', 'password_confirmation')
    end

    it 'create a new record with send_mail false' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::CREATE])
        ]
      )
      params = {
        data: {
          full_name: 'Random User',
          user_name: 'random_user',
          password: 'b12345678',
          password_confirmation: 'b12345678',
          email: 'random_user@localhost.com',
          agency_id: @agency_a.id,
          role_unique_id: @role.unique_id,
          send_mail: false
        }
      }
      post '/api/v2/users', params:, as: :json

      expect(response).to have_http_status(200)
      expect(json['data']['user_name']).to eq(params[:data][:user_name])
      expect(json['data']['send_mail']).to eq(params[:data][:send_mail])
    end

    it 'does not allow admin to create a user with unpermitted roles' do
      sign_in(@admin_user_c)

      post '/api/v2/users', params: { data: {
        full_name: 'New User', user_name: 'new_user', password: 'a12345632', password_confirmation: 'a12345632',
        email: 'new_user@localhost.com', agency_id: @agency_a.id, user_group_unique_ids: [@user_group_a.unique_id],
        role_unique_id: @role.unique_id
      } }, as: :json

      expect(response).to have_http_status(403)
      expect(User.find_by(user_name: 'new_user')&.role).not_to eq(@role)
    end
  end

  describe 'PATCH /api/v2/users/:id' do
    it 'updates an existing user with 200' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )
      params = {
        data: {
          full_name: 'Updated User 1',
          user_group_unique_ids: ['user-group-1'],
          identity_provider_unique_id: @identity_provider_b.unique_id,
          agency_office: nil,
          services: %w[service1 service2]
        }
      }

      patch("/api/v2/users/#{@user_a.id}", params:)

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_a.id)
      user1 = User.find_by(id: @user_a.id)
      expect(user1.full_name).to eq('Updated User 1')
      expect(user1.user_groups.map(&:unique_id)).to eq(params[:data][:user_group_unique_ids])
      expect(user1.agency_office).to be_nil
      expect(user1.services).to eq(%w[service1 service2])
      expect(user1.identity_provider.unique_id).to eq(@identity_provider_b.unique_id)
    end

    it 'keeps user signed in when password changed' do
      sign_in(@user_d)
      params = {
        data: {
          password: 'primer0!',
          password_confirmation: 'primer0!'
        }
      }
      patch("/api/v2/users/#{@user_d.id}", params:)
      expect(response).to have_http_status(200)
      get('/api/v2/roles')
      expect(response).to have_http_status(200)
      expect(controller.current_user).to eq(@user_d)
    end

    it 'does not change logged in user session when password changed on another user' do
      sign_in(@super_user)
      params = {
        data: {
          password: 'primer0!',
          password_confirmation: 'primer0!'
        }
      }
      patch("/api/v2/users/#{@user_c.id}", params:)
      expect(response).to have_http_status(200)
      get('/api/v2/roles')
      expect(response).to have_http_status(200)
      expect(controller.current_user).to eq(@super_user)
    end

    it "returns 403 if user isn't authorized to update users" do
      login_for_test
      params = {
        data: {
          full_name: 'Updated User 1'
        }
      }

      patch("/api/v2/users/#{@user_a.id}", params:)

      expect(response).to have_http_status(403)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq("/api/v2/users/#{@user_a.id}")
    end

    it 'returns a 404 when trying to update a user with a non-existant id' do
      login_for_test

      params = {
        data: {
          full_name: 'Updated User 1'
        }
      }

      patch('/api/v2/users/thisdoesntexist', params:)

      expect(response).to have_http_status(404)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users/thisdoesntexist')
    end

    it 'returns a 422 if the user is invalid' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )
      params = {
        data: {
          email: '@localhost.com'
        }
      }

      patch("/api/v2/users/#{@user_a.id}", params:)

      expect(response).to have_http_status(422)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq("/api/v2/users/#{@user_a.id}")
      expect(json['errors'][0]['detail']).to eq('email')
    end

    it 'does not change certain fields if target user is the current user' do
      sign_in(@user_d)

      user_name = 'test-user-changed-4'

      params = {
        data: {
          role_unique_id: 'test-role-1',
          identity_provider_unique_id: 'primeroims_2',
          agency_id: @agency_a.id,
          user_group_unique_ids: %w[user-group-1],
          user_name:
        }
      }

      patch("/api/v2/users/#{@user_d.id}", params:)

      @user_d.reload

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_d.id)
      expect(@user_d.role.unique_id).to eq(@role_manage_user.unique_id)
      expect(@user_d.agency.unique_id).to eq(@agency_b.unique_id)
      expect(@user_d.user_name).not_to eq(user_name)
      expect(@user_d.user_group_unique_ids).to be_empty
      expect(@user_d.identity_provider.unique_id).to eq(@identity_provider_a.unique_id)
    end

    it 'does not change the user groups if the current user is the target user' do
      sign_in(@user_c)

      params = { data: { user_group_unique_ids: %w[user-group-1] } }

      patch("/api/v2/users/#{@user_c.id}", params:)

      @user_c.reload

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_c.id)
      expect(@user_c.user_group_unique_ids).to match_array(%w[user-group-2])
    end

    it 'user accept the code of conduct' do
      sign_in(@user_c)
      params = {
        data: {
          code_of_conduct_id: @code_of_conduct.id
        }
      }

      patch "/api/v2/users/#{@user_c.id}", params:, as: :json

      expect(response).to have_http_status(200)
      expect(json['data']['user_name']).to eq(@user_c.user_name)
      expect(json['data']).to have_key('code_of_conduct_accepted_on')
    end

    it 'user accepts terms of use with server-side timestamp' do
      sign_in(@user_c)
      @agency_b.update(terms_of_use_enabled: true, terms_of_use_signed: true, terms_of_use_uploaded_at: 2.days.ago)

      freeze_time do
        params = {
          data: {
            accept_terms_of_use: true
          }
        }

        patch "/api/v2/users/#{@user_c.id}", params:, as: :json

        expect(response).to have_http_status(200)
        expect(json['data']['user_name']).to eq(@user_c.user_name)
        expect(@user_c.reload.terms_of_use_accepted_on).to eq(DateTime.now.utc)
      end
    end

    it 'does not allow admin to change user role to unpermitted roles' do
      sign_in(@admin_user_c)

      patch "/api/v2/users/#{@user_gbv.id}", params: { data: { role_unique_id: @super_role.unique_id } }, as: :json

      expect(response).to have_http_status(403)
      expect(@user_gbv.reload.role).to eq(@role_gbv)
    end
  end

  describe 'POST /api/v2/users/update_bulk' do
    before do
      @disable_multiple_permission = Permission.new(
        resource: Permission::USER,
        actions: [Permission::MANAGE, Permission::DISABLE_MULTIPLE]
      )
    end

    context 'when user has disable_multiple permission' do
      it 'disables multiple users by IDs' do
        login_for_test(permissions: [@disable_multiple_permission])

        params = {
          data: {
            ids: [@user_a.id, @user_b.id]
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(200)

        @user_a.reload
        @user_b.reload

        expect(@user_a.disabled).to be_truthy
        expect(@user_b.disabled).to be_truthy
        expect(@user_c.reload.disabled).to be_falsey
      end

      it 'disables users by filters (agency)' do
        login_for_test(permissions: [@disable_multiple_permission])

        params = {
          data: {
            agency: @agency_a.id
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(200)

        @user_a.reload
        @user_b.reload
        @user_c.reload

        expect(@user_a.disabled).to be_truthy
        expect(@user_b.disabled).to be_truthy
        expect(@user_c.disabled).to be_falsey
      end

      it 'disables users by filters (user_group_ids)' do
        login_for_test(permissions: [@disable_multiple_permission])

        params = {
          data: {
            user_group_ids: @user_group_a.unique_id
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(200)

        @user_a.reload
        @user_c.reload

        expect(@user_a.disabled).to be_truthy
        expect(@user_c.disabled).to be_falsey
      end

      it 'disables users by query filter' do
        login_for_test(permissions: [@disable_multiple_permission])

        params = {
          data: {
            query: 'Test User 1'
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(200)

        @user_a.reload
        @user_b.reload

        expect(@user_a.disabled).to be_truthy
        expect(@user_b.disabled).to be_falsey
      end

      it 'updates updated_at timestamp' do
        login_for_test(permissions: [@disable_multiple_permission])

        original_updated_at = @user_a.updated_at

        params = {
          data: {
            ids: [@user_a.id]
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(200)

        @user_a.reload
        expect(@user_a.updated_at).to be > original_updated_at
      end
    end

    context 'when user does not have disable_multiple permission' do
      it 'returns 403 forbidden' do
        login_for_test(
          permissions: [
            Permission.new(resource: Permission::USER, actions: [Permission::READ])
          ]
        )

        params = {
          data: {
            ids: [@user_a.id, @user_b.id]
          }
        }

        post '/api/v2/users/update_bulk', params:, as: :json

        expect(response).to have_http_status(403)
        expect(json['errors'].size).to eq(1)
        expect(json['errors'][0]['resource']).to eq('/api/v2/users/update_bulk')
      end
    end
  end

  describe 'POST /api/v2/users/send_emails' do
    before do
      clear_enqueued_jobs
      @send_email_multiple_permission = Permission.new(
        resource: Permission::USER,
        actions: [Permission::SEND_EMAIL_MULTIPLE]
      )
    end

    context 'when user has send_email_multiple permission' do
      it 'enqueues a bulk email job for the selected ids' do
        login_for_test(permissions: [@send_email_multiple_permission])

        params = {
          data: {
            ids: [@user_a.id, @user_b.id],
            subject: 'A subject',
            message: 'A message'
          }
        }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(200)
        expect(json['data']['subject']).to eq('A subject')
        expect(json['data']['message']).to eq('A message')

        bulk_email_job = enqueued_jobs.find { |job| job[:job] == BulkUserEmailJob }
        expect(bulk_email_job).to be_present
        expect(bulk_email_job[:args][1]).to include(
          'ids' => [@user_a.id, @user_b.id], 'subject' => 'A subject', 'message' => 'A message'
        )
      end

      it 'enqueues a bulk email job for a filter query' do
        login_for_test(permissions: [@send_email_multiple_permission])

        params = {
          data: {
            agency: @agency_a.id,
            subject: 'A subject',
            message: 'A message'
          }
        }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(200)
        expect(enqueued_jobs.find { |job| job[:job] == BulkUserEmailJob }).to be_present
      end

      it 'passes the list filters through to the job' do
        login_for_test(permissions: [@send_email_multiple_permission])

        params = {
          data: {
            subject: 'A subject',
            message: 'A message',
            disabled: ['false'],
            role_id: [@role.id],
            user_group_ids: [@user_group_a.unique_id],
            last_access: { from: '2010-01-01T00:00:00Z', to: '2010-01-31T00:00:00Z' }
          }
        }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(200)

        expect(BulkUserEmailJob).to have_been_enqueued.with(
          anything,
          hash_including(
            'disabled' => ['false'],
            'role_id' => [@role.id],
            'user_group_ids' => [@user_group_a.unique_id],
            'last_access' => hash_including(
              'from' => Time.zone.parse('2010-01-01T00:00:00Z'),
              'to' => Time.zone.parse('2010-01-31T00:00:00Z')
            )
          )
        )
      end

      it 'returns 422 if the message is missing' do
        login_for_test(permissions: [@send_email_multiple_permission])

        params = { data: { ids: [@user_a.id], subject: 'A subject' } }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(422)
        expect(enqueued_jobs.find { |job| job[:job] == BulkUserEmailJob }).to be_nil
      end

      it 'returns 422 if the subject is missing' do
        login_for_test(permissions: [@send_email_multiple_permission])

        params = { data: { ids: [@user_a.id], message: 'A message' } }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(422)
        expect(enqueued_jobs.find { |job| job[:job] == BulkUserEmailJob }).to be_nil
      end
    end

    context 'when user has the manage permission on users' do
      it 'enqueues a bulk email job' do
        login_for_test(
          permissions: [Permission.new(resource: Permission::USER, actions: [Permission::MANAGE])]
        )

        params = {
          data: {
            ids: [@user_a.id],
            subject: 'A subject',
            message: 'A message'
          }
        }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(200)
        expect(enqueued_jobs.find { |job| job[:job] == BulkUserEmailJob }).to be_present
      end
    end

    context 'when user does not have send_email_multiple permission' do
      it 'returns 403 forbidden' do
        login_for_test(
          permissions: [
            Permission.new(resource: Permission::USER, actions: [Permission::READ])
          ]
        )

        params = {
          data: {
            ids: [@user_a.id, @user_b.id],
            subject: 'A subject',
            message: 'A message'
          }
        }

        post '/api/v2/users/send_emails', params:, as: :json

        expect(response).to have_http_status(403)
        expect(json['errors'].size).to eq(1)
        expect(json['errors'][0]['resource']).to eq('/api/v2/users/send_emails')
      end
    end
  end

  describe 'DELETE /api/v2/users/:id' do
    it 'successfully deletes a user with a code of 200' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )

      delete "/api/v2/users/#{@user_a.id}"

      expect(response).to have_http_status(200)
      expect(json['data']['id']).to eq(@user_a.id)
    end

    it "returns 403 if user isn't authorized to delete users" do
      login_for_test
      delete "/api/v2/users/#{@user_a.id}"

      expect(response).to have_http_status(403)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq("/api/v2/users/#{@user_a.id}")
    end

    it 'returns a 404 when trying to delete a form with a non-existant id' do
      login_for_test(
        permissions: [
          Permission.new(resource: Permission::USER, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::AGENCY, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::USER_GROUP, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::METADATA, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::SYSTEM, actions: [Permission::MANAGE]),
          Permission.new(resource: Permission::ROLE, actions: [Permission::MANAGE])
        ],
        group_permission: Permission::ADMIN_ONLY
      )

      delete '/api/v2/users/thisdoesntexist'

      expect(response).to have_http_status(404)
      expect(json['errors'].size).to eq(1)
      expect(json['errors'][0]['resource']).to eq('/api/v2/users/thisdoesntexist')
    end
  end

  after :each do
    clean_data(User, FormSection, Role, PrimeroModule, Agency, PrimeroProgram, UserGroup, CodeOfConduct)
  end
end
