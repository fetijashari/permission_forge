# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Cache
    # Cache::UserKeys: the one definition of a user's keys. 0.16 keeps its
    # entries under v3 (the hash carries the custom permissions) and an
    # invalidation removes the v2 entries of 0.14 and 0.15 too; the bare
    # keys of 0.13 (`user_<id>`, `tenant_<t>_user_<id>`) are no longer the gem's.
    class UserKeysTest < ActiveSupport::TestCase
      test 'an invalidation names the stamp, the v3 keys and the v2 keys of 0.15, and no bare key of 0.13' do
        target = UserKeys.invalidation(7, tenant_id: 3, ambient_key: UserKeys.hash_key(7, nil))

        assert_equal 'user_7_invalidation', target[:stamp_key]
        assert_equal %w[v3:user_7 v3:tenant_3_user_7 v2:user_7 v2:tenant_3_user_7], target[:keys]
        assert_empty target[:keys].grep(/\A(?:tenant_\d+_)?user_7\z/), 'no bare key'
      end

      test 'the entries live under v3, the v2 entries of 0.15 are the previous namespace' do
        assert_equal 'v3', UserKeys::ENTRY_NAMESPACE
        assert_equal ['v2'], UserKeys::PREVIOUS_ENTRY_NAMESPACES
        assert_equal %w[v3 v2], UserKeys.namespaces
      end

      test 'a cache:clear by pattern reaches the entries of one namespace only' do
        regexp, globs = UserKeys.entry_patterns(UserKeys::ENTRY_NAMESPACE, prefix: 'pf')

        assert_match regexp, 'pf:v3:user_7'
        assert_match regexp, 'pf:v3:tenant_3_user_7'
        assert_no_match regexp, 'pf:v2:user_7'
        assert_no_match regexp, 'pf:user_7'
        assert_equal %w[pf:v3:user_* pf:v3:tenant_*_user_*], globs
      end
    end
  end
end
