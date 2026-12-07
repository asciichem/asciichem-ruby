# frozen_string_literal: true

module AsciiChem
  module Molfile
    # The tetrahedral centre's parity over a flat drawing — the InChI
    # reference's `set_stereo_atom_parity` 2D path (ichister.c), the same
    # port the native engine's `tetra_geometry` carries. The laid
    # molfile writer reads its own drawings with it before emitting a
    # wedge: the parity the reader will derive, and whether the drawn
    # directions define one at all.
    #
    # Per centre: every ligand is lifted to 3D — a wedged one carries
    # z = ± its drawn length — and normalized to unit length. A
    # three-ligand centre appends its implicit hydrogen at −(sum of the
    # three); a four-ligand centre reads its four drawn directions. The
    # flat-drawing ambiguity test (`Get2DTetrahedralAmbiguity`) gates the
    # read; with the origin moved to ligand 0, the parity is the sign of
    # the triple product of ligands 1, 2 and the last ligand (odd when
    # negative, even when positive), inverted once for the appended
    # hydrogen.
    module FlatParity
      # `MIN_ANGLE`: the 5.73° threshold for proximity to a straight angle.
      MIN_ANGLE = 0.10
      # `MIN_SINE`: the least edge/plane sine a readable tetrahedron shows.
      MIN_SINE = 0.03
      # `MIN_SINE_SQUARE`: a tetrahedron close to a parallelogram.
      MIN_SINE_SQUARE = 0.125
      # `MIN_SINE_EDGE`: the sine-over-least-edge ratio for long edges.
      MIN_SINE_EDGE = 0.167
      # `MIN_LEN_STRAIGHT`: two unit bonds in a straight line.
      MIN_LEN_STRAIGHT = 1.9
      # `MAX_EDGE_RATIO`: the max/min edge ratio of a parallelogram-like
      # tetrahedron under bond normalization.
      MAX_EDGE_RATIO = 2.5
      # `MIN_BOND_LEN`: a shorter bond voids the drawing.
      MIN_BOND_LEN = 0.000_001
      # `ZERO_FLOAT`: the triple product's zero.
      ZERO_FLOAT = 1.0e-12
      # `ZERO_ANGLE`: two bonds read as one direction.
      ZERO_ANGLE = 0.000_001
      # `MPY_SINE` under bond normalization.
      MPY_SINE = 1.0

      T2D_OKAY = 1
      T2D_WARN = 2
      T2D_UNDF = 4

      # The AB_PARITY_ODD (1) / AB_PARITY_EVEN (2) values; the ill-defined
      # states read as the symbols.
      UNKNOWN = :unknown
      UNDEFINED = :undefined

      module_function

      # The reference's atom parity for one centre: `ligands` are the
      # heavy ligands' `[x, y]` offsets from the centre in neighbour
      # order, three (plus the implicit hydrogen) or four of them;
      # `lifts` how each ligand's bond reads at the centre — `:plane`,
      # `:up` (a wedge), `:down` (a hash), `:either` (the wiggly code).
      # Returns 1 / 2, `UNKNOWN`, or `UNDEFINED`.
      def parity(ligands, lifts)
        count = ligands.length
        coord = Array.new(4) { [0.0, 0.0, 0.0] }
        num_z = 0
        wedged = 0
        ligands.each_with_index do |(x, y), slot|
          length_xy = Math.sqrt((x * x) + (y * y))
          z = case lifts[slot]
              when :either then return UNKNOWN
              when :up
                num_z += 1
                wedged += 1
                length_xy
              when :down
                num_z += 1
                wedged += 1
                -length_xy
              else 0.0
              end
          coord[slot] = [x, y, z]
        end
        # Two-dimensional: every z-carrying ligand is a wedge.
        two_d = wedged == num_z && num_z != 0

        rmax = 0.0
        rmin = 0.0
        coord.each_with_index do |vector, slot|
          break if slot >= count

          length = len3(vector)
          return UNDEFINED if length < MIN_BOND_LEN

          inverse = 1.0 / length
          coord[slot] = [vector[0] * inverse, vector[1] * inverse, vector[2] * inverse]
          rmax = slot.zero? ? length : [rmax, length].max
          rmin = slot.zero? ? length : [rmin, length].min
        end
        return UNDEFINED if rmin / rmax < MIN_SINE

        appends = count == 3
        if appends
          # The implicit hydrogen closes the tetrahedron.
          return UNDEFINED if num_z.zero? || three_in_one_plane?(coord)

          coord[3] = [-(coord[0][0] + coord[1][0] + coord[2][0]),
                      -(coord[0][1] + coord[1][1] + coord[2][1]),
                      -(coord[0][2] + coord[1][2] + coord[2][2])]
          length = len3(coord[3])
          # The sp3 fix: the added length rescales the side it falls on.
          if length > 1.0
            rmax *= length
          else
            rmin *= length
          end
          return UNDEFINED if length < MIN_BOND_LEN || rmin / rmax < MIN_SINE
        elsif num_z.zero? || four_in_one_plane?(coord)
          return UNDEFINED
        end

        ambiguity_flags = 0
        if two_d
          flags = ambiguity(coord, appends)
          return UNDEFINED if flags.nil?
          return UNDEFINED if flags.anybits?(T2D_UNDF)

          ambiguity_flags = flags
        end

        # The origin moves to ligand 0 (the fourth vertex is the
        # appended hydrogen at a three-ligand centre).
        (1..3).each do |slot|
          coord[slot] = sub(coord[slot], coord[0])
        end
        triple, min_sine = triple_and_edge_sine([coord[1], coord[2], coord[3]], appends)
        if triple.abs > ZERO_FLOAT &&
           (min_sine > MIN_SINE ||
            (min_sine.abs > ZERO_FLOAT && ambiguity_flags.anybits?(T2D_OKAY)))
          value = triple > 0.0 ? 2 : 1
          value = 3 - value if appends
          value
        else
          UNDEFINED
        end
      end

      def len3(v)
        Math.sqrt((v[0] * v[0]) + (v[1] * v[1]) + (v[2] * v[2]))
      end

      def sub(a, b)
        [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
      end

      def cross(a, b)
        [(a[1] * b[2]) - (a[2] * b[1]),
         -((a[0] * b[2]) - (a[2] * b[0])),
         (a[0] * b[1]) - (a[1] * b[0])]
      end

      # `triple_prod`: (a × b) · c, with the sine between c and the plane
      # of a and b when asked (`sine` is an optional one-element sink).
      def triple_prod(a, b, c, sine = nil)
        ab = cross(a, b)
        product = (ab[0] * c[0]) + (ab[1] * c[1]) + (ab[2] * c[2])
        if sine
          abs_c = len3(c)
          abs_ab = len3(ab)
          sine[0] = if abs_c > 1.0e-7 && abs_ab > 1.0e-7
                      MPY_SINE * product / (abs_c * abs_ab)
                    else
                      0.0
                    end
        end
        product
      end

      # `triple_prod_and_min_abs_sine`: the last triple product and the
      # least sine over the three cyclic readings.
      def triple_and_min_sine(v)
        least = 9999.0
        product = 0.0
        sine = [0.0]
        [[0, 1, 2], [1, 2, 0], [2, 0, 1]].each do |a, b, c|
          product = triple_prod(v[a], v[b], v[c], sine)
          least = [least, sine[0].abs].min
        end
        [product, least]
      end

      # `are_3_vect_in_one_plane`: the centre and three ligands.
      def three_in_one_plane?(coord)
        triple_and_min_sine([coord[0], coord[1], coord[2]])[1] <= MIN_SINE
      end

      # `are_4at_in_one_plane`: four ligands, the least sine over each
      # ligand as the corner.
      def four_in_one_plane?(coord)
        least = Float::MAX
        4.times do |corner|
          rest = []
          4.times do |other|
            rest << sub(coord[other], coord[corner]) if other != corner
          end
          least = [least, triple_and_min_sine(rest)[1]].min
        end
        least <= MIN_SINE
      end

      # `triple_prod_and_min_abs_sine2` over the three ligands past the
      # origin: the triple product and the minimum edge/plane sine the
      # defined/undefined decision reads (the central-atom-outside test
      # only raises the warning flag and is left out).
      def triple_and_edge_sine(v, appends)
        a, b, c = v
        sine = [0.0]
        product = triple_prod(a, b, c, sine)
        sine = MPY_SINE * sine[0].abs

        e0 = sub(c, b)
        e1 = sub(a, c)
        e2 = sub(b, a)
        e03 = len3(a)
        e13 = len3(b)
        e23 = len3(c)
        e02 = len3(e1)
        e12 = len3(e0)
        e01 = len3(e2)

        min_edge = [e03, e13, e01].min
        min_edge_no_expl = min_edge
        min_edge = [min_edge, e23, e02, e12].min
        max_edge = [e03, e13, e01].max
        max_edge_no_expl = max_edge
        max_edge = [max_edge, e23, e02, e12].max
        long_edges = if appends
                       max_edge_no_expl < MAX_EDGE_RATIO * min_edge_no_expl
                     else
                       max_edge < MAX_EDGE_RATIO * min_edge
                     end

        return [product, sine] if sine <= MIN_SINE

        volume = product.abs
        s0 = volume / len3(cross(b, c))
        s1 = volume / len3(cross(a, c))
        s2 = volume / len3(cross(a, b))
        s3 = volume / len3(cross(e0, e1))
        ratios = [s0 / e01, s0 / e02, s0 / e03,
                  s1 / e01, s1 / e12, s1 / e13,
                  s2 / e02, s2 / e12, s2 / e23,
                  s3 / e03, s3 / e13, s3 / e23]
        least = ratios.min
        sine_out = MPY_SINE * least
        if long_edges && !appends && max_edge >= MIN_LEN_STRAIGHT && sine_out < MIN_SINE_SQUARE
          sine_out = MIN_SINE / 2.0 # force undefined: a possible planar tetragon
        end
        if long_edges && sine_out < MIN_SINE_SQUARE &&
           sine_out < MIN_SINE_EDGE * min_edge_no_expl
          sine_out = MIN_SINE / 2.0
        end
        [product, sine_out]
      end

      # `Get2DTetrahedralAmbiguity` under the default run's sp3 fix
      # (`bFix2DstereoBorderCase` on): the `T2D_*` flag set over the
      # lifted ligands, nil on the reference's −1 (a program error, read
      # as undefined). The appended hydrogen takes no part.
      def ambiguity(coord, appends)
        one_pi = Math::PI
        two_pi = 2.0 * one_pi
        count = appends ? 3 : 4

        direction = Array.new(4, 0.0)
        kind = Array.new(4, 0)
        num_up = 0
        num_dn = 0
        count.times do |slot|
          angle = Math.atan2(coord[slot][1], coord[slot][0])
          angle += two_pi if angle.negative?
          direction[slot] = angle
          kind[slot] = if coord[slot][2].positive?
                         1
                       elsif coord[slot][2].negative?
                         -1
                       else
                         0
                       end
          if kind[slot].positive?
            num_up += 1
          elsif kind[slot].negative?
            num_dn += 1
          end
        end
        # The wedged direction in majority is read as "Up".
        if num_up < num_dn
          kind.map!(&:-@)
          num_up, num_dn = [num_dn, num_up]
        end
        return T2D_UNDF if num_up.zero?

        order = (0...count).sort_by { |slot| [direction[slot], slot] }

        # The longest contiguous run of Up bonds around the centre: where
        # it starts and how long it is.
        first_up, len_up = longest_up_run(kind, order, count)

        # The border cases (the default run's fix): a bond sharing the
        # Up run's edge angle swaps in to enlarge the run — first right
        # after the run, then right before it.
        first_up, len_up = enlarge_up_run(kind, order, direction, first_up, len_up, count)

        # Turn the bonds so the first Up bond points at zero.
        alpha = direction[order[first_up]]
        count.times do |slot|
          next if slot == order[first_up]

          angle = direction[slot] - alpha
          angle += two_pi if angle.negative?
          direction[slot] = angle
        end
        direction[order[first_up]] = 0.0
        # A direction relative to the first Up bond, normalized to [0, 2π).
        at = lambda do |offset|
          angle = direction[order[(first_up + offset) % count]] - direction[order[first_up]]
          angle += two_pi if angle.negative?
          angle
        end

        if count == 3
          flags = three_bond_flags(num_up, num_dn, at)
        elsif count == 4
          flags = four_bond_flags(num_up, num_dn, len_up, kind, order, first_up, count, at)
          if flags == T2D_OKAY
            # A warning when every bond sits inside a half-plane.
            count.times do |slot|
              span = direction[order[(slot + count - 1) % count]] - direction[order[slot]]
              span += two_pi if span.negative?
              if span < one_pi - MIN_ANGLE
                flags |= T2D_WARN
                break
              end
            end
          end
        else
          return nil
        end
        flags
      end

      # The longest contiguous run of Up bonds around the centre: where
      # it starts and how long it is.
      def longest_up_run(kind, order, count)
        longest = 0
        run = 0
        in_run = false
        first_up = 0
        run_start = 0
        step = 0
        while step < count || in_run
          if kind[order[step % count]].positive?
            if in_run
              run += 1
            else
              in_run = true
              run = 1
              run_start = step % count
            end
          elsif in_run
            if run > longest
              first_up = run_start
              longest = run
            end
            in_run = false
          end
          step += 1
        end
        [first_up, longest]
      end

      # The default run's border cases: a bond sharing the Up run's
      # edge angle swaps in to enlarge the run — first right after the
      # run, then right before it. Returns where the run starts and how
      # long it is.
      def enlarge_up_run(kind, order, direction, first_up, len_up, count)
        [[1, :after], [1, :before]].each do |_, side|
          next if count - len_up < 2

          (1...(count - len_up)).each do |offset|
            entry = if side == :after
                      [(first_up + len_up) % count, (first_up + len_up + offset) % count]
                    else
                      [(first_up + count - 1) % count, (first_up + count - offset - 1) % count]
                    end
            next1, next2 = entry
            next unless kind[order[next2]].positive?
            next unless (direction[order[next1]] - direction[order[next2]]).abs < ZERO_ANGLE

            order[next1], order[next2] = order[next2], order[next1]
            first_up = next1 if side == :before
            len_up += 1
            break
          end
        end
        [first_up, len_up]
      end

      # `Get2DTetrahedralAmbiguity` over three bonds: one Up bond needs
      # its two in-plane bonds out of one line; two need the third bond
      # facing them.
      def three_bond_flags(num_up, num_dn, at)
        one_pi = Math::PI
        two_pi = 2.0 * one_pi
        case num_up
        when 1
          return T2D_UNDF | T2D_WARN if num_dn.positive?

          # The two in-plane bonds must not lie in one line.
          angle = at.call(2) - at.call(1)
          if (angle - one_pi) < -MIN_ANGLE || (angle - one_pi) > MIN_ANGLE
            T2D_OKAY
          else
            T2D_UNDF | T2D_WARN
          end
        when 2
          return T2D_OKAY if num_dn.zero?

          between = at.call(1) - at.call(0)
          if between > one_pi - MIN_ANGLE
            T2D_OKAY
          elsif between < (two_pi / 3.0) - MIN_ANGLE
            T2D_UNDF | T2D_WARN
          else
            # The third bond must face the two Up bonds.
            bisector = ((at.call(0) + at.call(1)) / 2.0) - one_pi
            bisector += two_pi if bisector.negative?
            limit = if between < (two_pi / 3.0) + MIN_ANGLE
                      MIN_ANGLE * 3.0 / 2.0
                    else
                      (between * 3.0 / 2.0) - one_pi
                    end
            off = bisector - at.call(2)
            if off < -limit || off > limit
              T2D_UNDF | T2D_WARN
            else
              T2D_OKAY
            end
          end
        when 3 then T2D_OKAY
        end
      end

      # `Get2DTetrahedralAmbiguity` over four bonds: one Up bond with a
      # Down opposite it needs the in-plane pair near a straight line;
      # two Up bonds are okay apart, and adjacent need a collinear pair
      # to resolve them.
      def four_bond_flags(num_up, num_dn, len_up, kind, order, first_up, count, at)
        one_pi = Math::PI
        two_pi = 2.0 * one_pi
        angle_and_pi_max_diff = 2.0 * Math.atan2(1.0, Math.sqrt(7.0))
        case num_up
        when 1
          return T2D_OKAY if num_dn.zero? && ((at.call(3) - at.call(1)) >= one_pi - MIN_ANGLE)
          return T2D_OKAY | T2D_WARN if num_dn.zero?

          if kind[order[(first_up + 2) % count]].negative?
            # Up, in plane, Down, in plane: undefined unless the two
            # in-plane bonds are near a straight line.
            angle = at.call(3) - at.call(1)
            if (angle - one_pi).abs < angle_and_pi_max_diff + MIN_ANGLE
              T2D_UNDF | T2D_WARN
            else
              T2D_OKAY
            end
          else
            T2D_OKAY
          end
        when 2
          return T2D_OKAY if len_up == 1

          across = (two_pi - (at.call(3) - at.call(0))).abs
          between = (at.call(2) - at.call(1)).abs
          if (across < (2.0 * ZERO_ANGLE) && between > MIN_ANGLE) ||
             (between < (2.0 * ZERO_ANGLE) && across > MIN_ANGLE)
            T2D_OKAY | T2D_WARN
          else
            T2D_UNDF | T2D_WARN
          end
        when 3
          flags = T2D_OKAY
          flags |= T2D_WARN if at.call(2) - at.call(0) < one_pi - MIN_ANGLE
          flags
        when 4 then T2D_UNDF | T2D_WARN
        end
      end
    end
  end
end
