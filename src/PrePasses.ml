(** This files contains passes we apply on the AST *before* calling the
    (concrete/symbolic) interpreter on it *)

open Types
open TypesUtils
open Expressions
open ExpressionsUtils
open LlbcAst
open Utils
open LlbcAstUtils
open Errors

let log = Logging.pre_passes_log

let statement_to_string (crate : crate) =
  let fmt_env = Print.crate_to_fmt_env crate in
  Print.statement_to_string fmt_env "" "  "

let call_to_string (crate : crate) =
  let fmt_env = Print.crate_to_fmt_env crate in
  Print.call_to_string fmt_env "  "

let fun_decl_ref_to_string (crate : crate) =
  let fmt_env = Print.crate_to_fmt_env crate in
  Print.fun_decl_ref_to_string fmt_env

let generic_args_to_string (crate : crate) (generics : generic_args) =
  let fmt_env = Print.crate_to_fmt_env crate in
  let generics, traits = Print.generic_args_to_strings fmt_env generics in
  "<" ^ String.concat ", " (generics @ traits) ^ ">"

let generic_params_to_string (crate : crate) (generics : generic_params) =
  let fmt_env = Print.crate_to_fmt_env crate in
  let generics, traits = Print.generic_params_to_strings fmt_env generics in
  "<" ^ String.concat ", " (generics @ traits) ^ ">"

(** Erase the useless body regions.

    We erase the body regions which appear in:
    - locals
    - places

    We only keep those used in function calls. *)
let erase_body_regions (crate : crate) (f : fun_decl) : fun_decl =
  let f0 = f in

  let erase_visitor =
    object
      inherit [_] map_statement

      method! visit_fn_operand _ x =
        (* Do not erase the use of body regions inside function operands *)
        x

      method! visit_RBody _ _ = RErased
      method! visit_RVar _ _ = RErased
    end
  in

  (* Map  *)
  let body =
    match f.body with
    | StructuredBody body ->
        let body =
          {
            body with
            locals =
              {
                body.locals with
                locals =
                  List.map Contexts.local_erase_regions body.locals.locals;
              };
          }
        in
        StructuredBody
          { body with body = erase_visitor#visit_block 0 body.body }
    | other -> other
  in

  let f : fun_decl = { f with body } in
  [%ldebug
    let env = Print.crate_to_fmt_env crate in
    "Before/after [erase_body_regions]:\n"
    ^ Print.fun_decl_to_string env "" "  " f0
    ^ "\n\n"
    ^ Print.fun_decl_to_string env "" "  " f];
  f

(** Check that the body of a function only refers to functions and trait
    implementations which are in the crate.

    Charon registers (and names) the items it fails to translate, as well as the
    items excluded with [--exclude], but doesn't put their declarations in the
    crate. A body referring to such an item can't be translated: we report the
    missing item (by name) and the caller ignores the body. Without this check,
    the missing item triggers an internal error at the place where we first look
    it up, or, for trait implementations, is only noticed during the extraction
    (where it is printed as a [sorry]). We don't check the references to
    globals: some missing globals are legitimate (e.g., the vtables of the
    marker traits, which are removed by {!remove_vtables}). *)
let check_missing_items (crate : crate) (f : fun_decl) : fun_decl =
  match f.body with
  | StructuredBody body ->
      let missing = ref [] in
      let add span (id : item_id) =
        if not (List.exists (fun (_, id') -> id' = id) !missing) then
          missing := (span, id) :: !missing
      in
      let visitor =
        object
          inherit [_] iter_crate as super
          method! visit_statement _ st = super#visit_statement st.span st

          method! visit_fun_decl_id span id =
            if not (FunDeclId.Map.mem id crate.fun_decls) then
              add span (IdFun id)

          method! visit_trait_impl_id span id =
            if not (TraitImplId.Map.mem id crate.trait_impls) then
              add span (IdTraitImpl id)
        end
      in
      visitor#visit_expr_body body.span body;
      begin
        match List.rev !missing with
        | [] -> f
        | (span, _) :: _ as missing ->
            let fmt = Print.crate_to_fmt_env crate in
            let item_to_string (id : item_id) : string =
              let kind, id_str =
                match id with
                | IdType id -> ("type", TypeDeclId.to_string id)
                | IdTraitDecl id -> ("trait", TraitDeclId.to_string id)
                | IdTraitImpl id -> ("trait impl", TraitImplId.to_string id)
                | IdFun id -> ("function", FunDeclId.to_string id)
                | IdGlobal id -> ("global", GlobalDeclId.to_string id)
              in
              match List.assoc_opt id crate.item_names with
              | Some name -> kind ^ " '" ^ Print.name_to_string fmt name ^ "'"
              | None -> kind ^ " " ^ id_str
            in
            [%craise] span
              ("The body refers to items which are missing from the crate \
                (they were excluded with --exclude, or Charon failed to \
                translate them): "
              ^ String.concat ", "
                  (List.map (fun (_, id) -> item_to_string id) missing))
      end
  | _ -> f

(** Add the missing region arguments to the references to globals.

    Charon gives to the promoted constants of a closure the generics of the
    closure, including its region parameters (and the regions of the type of the
    constant), but references them with fewer region arguments (often none). For
    instance, in the body of the closure of [v.iter().any(|e| e.ty() == T::B)]:
    {[
      _8 = copy f :: { closure } :: { promoted_const }
    ]}
    where:
    {[
      const f::{closure}::{promoted_const}<'_0>: &'_ T = ...
    ]}
    The regions are erased in the bodies anyway: we use erased region arguments,
    as many as the global has region parameters. *)
let fix_global_region_args (crate : crate) (f : fun_decl) : fun_decl =
  let visitor =
    object
      inherit [_] map_statement as super

      method! visit_global_decl_ref env (gref : global_decl_ref) =
        let gref = super#visit_global_decl_ref env gref in
        match GlobalDeclId.Map.find_opt gref.id crate.global_decls with
        | Some decl
          when List.length gref.generics.regions
               <> List.length decl.generics.regions
               && List.length gref.generics.types
                  = List.length decl.generics.types ->
            let regions = List.map (fun _ -> RErased) decl.generics.regions in
            { gref with generics = { gref.generics with regions } }
        | _ -> gref
    end
  in
  match f.body with
  | StructuredBody body ->
      let body = { body with body = visitor#visit_block () body.body } in
      { f with body = StructuredBody body }
  | _ -> f

(** Replace the occurrences of [core::intrinsics::unreachable] with
    [UndefinedBehavior]. This helps with the analyzes and the symbolic
    evaluation (in particular, we stop the evaluation when encountering an
    [UndefinedBehavior] - this can help us avoid merging control-flow after a
    match for instance *)
let remove_unreachable (crate : crate) (f : fun_decl) : fun_decl =
  let impl_pat = NameMatcher.parse_pattern "core::intrinsics::unreachable" in
  let match_name = ExtractName.match_name crate in

  let is_unreachable (st : statement) : bool =
    match st.kind with
    | Call (call, _, _) -> (
        match call.func with
        | FnOpRegular { kind; _ } -> (
            match kind with
            | Fun fid ->
                let fun_decl =
                  [%silent_unwrap_opt_span] (Some st.span)
                    (FunDeclId.Map.find_opt fid crate.fun_decls)
                in
                match_name impl_pat fun_decl.item_meta.name
            | _ -> false)
        | FnOpDynamic _ -> false)
    | _ -> false
  in
  let rec update (stl : statement list) : statement list =
    match stl with
    | [] -> []
    | st :: stl ->
        if is_unreachable st then [ { st with kind = UndefinedBehavior } ]
        else st :: update stl
  in
  let visitor =
    object
      inherit [_] map_statement_base as super

      method! visit_block env b =
        let b = { b with statements = update b.statements } in
        super#visit_block env b
    end
  in
  match f.body with
  | StructuredBody body ->
      let body = { body with body = visitor#visit_block () body.body } in
      { f with body = StructuredBody body }
  | _ -> f

(** The Rust compiler generates a unique implementation of [Default] for arrays
    for every choice of length. For instance, if we write:
    {[
      let a: [u8; 32] = default ();
      let b: [u8; 64] = default ();
      ...
    ]}
    then rustc will introduce two different implementations of [Default]: an
    implementation for [u8; 32] and a different one for [u8; 64].

    For the purpose of the translation, we prefer using a single implementation
    which is generic in the length of the array. This pass thus replaces all the
    implementations of [Default<[T; N]>] with a single implementation.

    Concretely, we spot all the instances of [Default<[T; N]>] where [N] is a
    concrete array. We update the first such implementation so that it becomes
    generic in the length of the array, and replace all the other ones with this
    implementation. We also remove the useless implementations. *)
let update_array_default (crate : crate) : crate =
  let pctx = Print.crate_to_fmt_env crate in
  let impl_pat = NameMatcher.parse_pattern "core::default::Default" in
  let match_name = ExtractName.match_name crate in

  (* Helper: check whether a trait impl matches the [Default<[T; N]>] pattern,
     and if so return its array length [N]. We ignore the case where the length
     is equal to 0, because in this case rustc uses a different impl which
     doesn't require that the type of the elements also has a default
     implementation. *)
  let matches_default_array (impl : trait_impl) : constant_expr option =
    let trait_decl =
      [%silent_unwrap_opt_span] (Some impl.item_meta.span)
        (TraitDeclId.Map.find_opt impl.impl_trait.id crate.trait_decls)
    in
    if not (match_name impl_pat trait_decl.item_meta.name) then None
    else
      match impl.impl_trait.generics with
      | {
       regions = [];
       types =
         [
           TArray
             ( TVar (Free _),
               ({ kind = CInteger (UnsignedInteger (Usize, nv)); _ } as n),
               _ );
         ];
       const_generics = [];
       trait_refs = _;
      }
        when Z.to_int nv != 0 -> Some n
      | _ -> None
  in

  (* First pass: collect all the trait impls matching [Default<[T; N]>] and
     their default methods, together with the array length [N]. *)
  let impls = ref TraitImplId.Map.empty in
  let methods = ref FunDeclId.Map.empty in
  TraitImplId.Map.iter
    (fun _ (impl : trait_impl) ->
      match matches_default_array impl with
      | None -> ()
      | Some n ->
          [%ldebug
            "found a matching impl.\n - decl_generics: "
            ^ Print.generic_args_to_string pctx impl.impl_trait.generics];
          impls := TraitImplId.Map.add impl.def_id n !impls;
          [%sanity_check_opt_span] None
            (TraitMethodId.Map.cardinal impl.methods = 1);
          let meth = List.hd (TraitMethodId.Map.values impl.methods) in
          [%sanity_check_opt_span] None
            (meth.binder_params = empty_generic_params);
          let method_id = meth.binder_value.id in
          methods := FunDeclId.Map.add method_id n !methods)
    crate.trait_impls;
  let impls = !impls in
  let methods = !methods in

  (* If we didn't find any matching impl, there is nothing to do. *)
  if TraitImplId.Map.is_empty impls then crate
  else
    (* Pick the impl into which we will merge all the others.  Prefer the smallest id
       among the impls whose def_id appears in the declarations to extract, so that the
       merged impl is actually emitted. If none of the matching impls is in the
       declarations, fall back to the smallest id: the merging is still useful so that
       builtin name mappings (which match the generic pattern [@T; @N]) can resolve
       references at use sites. *)
    let decl_ids = ref TraitImplId.Set.empty in
    let collect_visitor =
      object
        inherit [_] iter_crate

        method! visit_trait_impl_id _ id =
          TraitImplId.Set.add_in_place id decl_ids
      end
    in
    List.iter
      (collect_visitor#visit_declaration_group ())
      (Option.get crate.declarations);
    let impls_in_decls =
      TraitImplId.Map.filter
        (fun id _ -> TraitImplId.Set.mem id !decl_ids)
        impls
    in
    let merged_impl_id, _ =
      if TraitImplId.Map.is_empty impls_in_decls then
        TraitImplId.Map.min_binding impls
      else TraitImplId.Map.min_binding impls_in_decls
    in
    let merged_impl =
      [%silent_unwrap_opt_span] None
        (TraitImplId.Map.find_opt merged_impl_id crate.trait_impls)
    in
    let merged_method =
      let meth = List.hd (TraitMethodId.Map.values merged_impl.methods) in
      meth.binder_value.id
    in

    (* Update the chosen merged_impl in place: make it generic in the
       array length. *)
    let merged_impl =
      let cg_id = ConstGenericVarId.zero in
      let cg : Types.constant_expr =
        { kind = CVar (Free cg_id); ty = TypesUtils.mk_usize_ty }
      in
      let elem_ty =
        match merged_impl.impl_trait.generics.types with
        | [ TArray ((TVar (Free _) as elem_ty), _, _) ] -> elem_ty
        | _ -> [%internal_error] merged_impl.item_meta.span
      in
      let generics =
        {
          merged_impl.impl_trait.generics with
          types = [ TArray (elem_ty, cg, None) ];
        }
      in
      let impl_trait = { merged_impl.impl_trait with generics } in
      let params =
        {
          merged_impl.generics with
          const_generics =
            [ { index = cg_id; name = "N"; ty = TypesUtils.mk_usize_ty } ];
        }
      in
      { merged_impl with impl_trait; generics = params }
    in

    (* Replace [merged_impl] in [crate.trait_impls] and filter out the
       other matching impls. *)
    let crate =
      {
        crate with
        trait_impls =
          TraitImplId.Map.filter_map
            (fun id impl ->
              if id = merged_impl.def_id then Some merged_impl
              else if TraitImplId.Map.mem id impls then None
              else Some impl)
            crate.trait_impls;
      }
    in

    (* Filter the functions *)
    let visit_fun id (fdecl : fun_decl) =
      match FunDeclId.Map.find_opt id methods with
      | None -> Some fdecl
      | Some _ ->
          if id = merged_method then (
            (* Update the method *)
            let cg_id = ConstGenericVarId.zero in
            let cg : Types.constant_expr =
              { kind = CVar (Free cg_id); ty = TypesUtils.mk_usize_ty }
            in
            let sg = fdecl.signature in
            [%sanity_check_opt_span] None (sg.inputs = []);
            match sg.output with
            | TArray ((TVar (Free _) as elem_ty), _, _) ->
                let generics =
                  {
                    fdecl.generics with
                    const_generics =
                      [
                        {
                          index = cg_id;
                          name = "N";
                          ty = TypesUtils.mk_usize_ty;
                        };
                      ];
                  }
                in
                let sg = { sg with output = TArray (elem_ty, cg, None) } in
                let fdecl = { fdecl with signature = sg; generics } in
                Some fdecl
            | _ -> [%internal_error] fdecl.item_meta.span)
          else (* Filter *)
            None
    in
    let filter_ids_visitor =
      object
        inherit [_] filter_decl_id

        method! visit_trait_impl_id _ id =
          match TraitImplId.Map.find_opt id impls with
          | None -> Some id
          | Some _ -> if id = merged_impl.def_id then Some id else None

        method! visit_fun_decl_id _ id =
          match FunDeclId.Map.find_opt id methods with
          | None -> Some id
          | Some _ -> if id = merged_method then Some id else None
      end
    in
    let crate =
      {
        crate with
        fun_decls = FunDeclId.Map.filter_map visit_fun crate.fun_decls;
        declarations =
          Some
            (filter_ids_visitor#visit_declaration_groups ()
               (Option.get crate.declarations));
      }
    in

    (* Update all the definitions in the crate *)
    let visitor =
      object
        inherit [_] map_crate_with_span as super

        method! visit_TraitImpl env impl_ref =
          match TraitImplId.Map.find_opt impl_ref.id impls with
          | None -> super#visit_TraitImpl env impl_ref
          | Some n ->
              super#visit_TraitImpl env
                {
                  id = merged_impl.def_id;
                  generics = { impl_ref.generics with const_generics = [ n ] };
                }

        method! visit_fn_ptr env fn_ptr =
          match fn_ptr.kind with
          | Fun fid -> begin
              match FunDeclId.Map.find_opt fid methods with
              | None -> super#visit_fn_ptr env fn_ptr
              | Some n ->
                  let fn_ptr =
                    {
                      kind = Fun merged_method;
                      generics = { fn_ptr.generics with const_generics = [ n ] };
                    }
                  in
                  super#visit_fn_ptr env fn_ptr
            end
          | _ -> super#visit_fn_ptr env fn_ptr
      end
    in
    visitor#visit_crate None crate

exception FoundStatement of statement

(** Check that loops:
    - do not contain early returns
    - do not continue/break to outer loops

    We also attempt to update the loops so that they have the proper shape (for
    instance, if a loop has returns but no breaks, we replace the returns with
    breaks, and move the returns after the loop).

    We do the following transformations:

    # Transformation 1:
    {[
      loop {
        if e {
          return;
        } else {
          continue;
        }
      }

        ~~>

      loop {
        if e {
          break;
        } else {
          continue;
        }
      };
      return;
    ]}

    # Transformation 2:
    {[
      loop {
        if e0 {
          st0;
          return;
        } else if e1 {
          st1;
          break;
        } else {
          continue;
        }
      }
      st2;
      return;

        ~~>

      loop {
        if e0 {
          st0;
          break;
        } else if e1 {
          st1;
          st2;
          break;
        } else {
          continue;
        }
      }
      return;
    ]}

    # Transformation 3:
    {[
      loop {
        if e0 {
          st0;
          return;
        } else if e1 {
          st1;
          break;
        } else {
          continue;
        }
      }
      st2;
      panic;

        ~~>

      loop {
        if e0 {
          st0;
          break;
        } else if e1 {
          st1;
          st2;
          panic;
        } else {
          continue;
        }
      }
      return;
    ]} *)
let update_loops (crate : crate) (f : fun_decl) : fun_decl =
  let f0 = f in
  let span = f.item_meta.span in

  let visitor =
    object (self)
      inherit [_] map_statement as super

      (* [after]: the list of statements coming *after* this one in this block.

         We return:
         - the list of statements resulting from updating the current statement
         - the list of statements to put after and that are yet to be updated
           (the reason is that we might have moved some of those statements
           inside the current statement).
      *)
      method update_statement (depth : int) (st : statement)
          (after : statement list) : statement list * statement list =
        match st.kind with
        | Loop loop -> (
            (* Recursively update the loop.

               Note that doing this will raise an exception if we find a loop with
               an early return. *)
            try ([ { st with kind = self#visit_Loop (depth + 1) loop } ], after)
            with FoundStatement return_st ->
              (* An exception was raised: it means we found a return in the loop: attempt
                 to replace it with a break.

                 There are 2 cases:
                 - either the loop does not contain any break, in which case we
                   can simply replace the return with a break, and move the return
                   after the loop (this is transformation 1 above)
                 - or there is already a break in the loop: we can apply transformation 2
                   (resp., 3) if the statements after the loop end with a return (resp., a panic)
              *)
              let block_has_no_breaks (b : block) : bool =
                let visitor =
                  object
                    inherit [_] iter_statement
                    method! visit_Break _ _ = raise Found
                  end
                in
                try
                  visitor#visit_block () b;
                  true
                with Found -> false
              in
              if block_has_no_breaks loop then (* Transformation 1 *)
                let block_replace (b : block) : block =
                  let visitor =
                    object
                      inherit [_] map_statement
                      method! visit_Loop i loop = super#visit_Loop (i + 1) loop

                      method! visit_Return i =
                        [%sanity_check] span (i = 0);
                        (* Replace the return with a break *)
                        Break i
                    end
                  in
                  visitor#visit_block 0 b
                in
                let loop = block_replace loop in
                let loop : statement = { st with kind = Loop loop } in
                let loop = super#visit_statement depth loop in
                let return : statement =
                  {
                    span = st.span;
                    statement_id =
                      StatementId.zero (* we'll refresh this later *);
                    kind = Return;
                    comments_before = [];
                  }
                in
                ([ loop; return ], after)
              else
                (* Transformations 2 and 3 *)
                (* Check if the statements after the loop end with a return or a panic.
                   We output the statements with which to replace breaks.
                *)
                (* The statements after the loop may themselves contain
                   returns (in the branches of an [if then else], for
                   instance): as we move them inside the loop, we also replace
                   those with breaks (the return value has already been
                   written to the return variable, and the loop is followed by
                   a return). We don't dive into the inner loops: their returns
                   are not supported anyway. *)
                let replace_returns_in_after =
                  object
                    inherit [_] map_statement
                    method! visit_Loop _ loop = Loop loop
                    method! visit_Return _ = Break 0
                  end
                in
                let rec decompose_after (after : statement list) :
                    statement list =
                  match after with
                  | [] ->
                      [%craise] span
                        "Early returns inside of loops are not supported yet"
                  | st :: after -> (
                      match st.kind with
                      | Return -> [ { st with kind = Break 0 } ]
                      | Panic _ | UnwindTerminate | UndefinedBehavior -> [ st ]
                      | _ ->
                          replace_returns_in_after#visit_statement () st
                          :: decompose_after after)
                in
                let after = decompose_after after in
                let replace (st : statement) : statement list =
                  match st.kind with
                  | Return ->
                      (* Replace the return with a break *)
                      [ { st with kind = Break 0 } ]
                  | Break i ->
                      (* Move the statements [after] before the break *)
                      [%cassert] span (i = 0)
                        "Breaks to outer loops are not supported yet";
                      after
                  | _ -> [ st ]
                in

                let block_visitor =
                  object (self)
                    inherit [_] map_statement_base as super

                    method! visit_Loop depth loop =
                      super#visit_Loop (depth + 1) loop

                    method! visit_block depth b =
                      (* Only replace if the depth is 0 (it means we haven't dived
                         into an inner loop) *)
                      if depth = 0 then
                        let update st =
                          replace (self#visit_statement depth st)
                        in
                        {
                          b with
                          statements =
                            List.flatten (List.map update b.statements);
                        }
                      else b
                  end
                in

                let loop = block_visitor#visit_block 0 loop in
                let loop : statement = { st with kind = Loop loop } in
                let loop = super#visit_statement depth loop in
                ([ loop; return_st ], []))
        | _ -> ([ self#visit_statement depth st ], after)

      method! visit_block depth (block : block) : block =
        let rec update (stl : statement list) : statement list =
          match stl with
          | [] -> []
          | st :: stl ->
              let stl0, stl1 = self#update_statement depth st stl in
              stl0 @ update stl1
        in
        { block with statements = update block.statements }

      method! visit_Break depth i =
        [%cassert] span (i = 0) "Breaks to outer loops are not supported yet";
        super#visit_Break depth i

      method! visit_Continue depth i =
        [%cassert] span (i = 0) "Continue to outer loops are not supported yet";
        super#visit_Continue depth i

      method! visit_statement depth st =
        match st.kind with
        | Return ->
            [%cassert] span (depth <= 1)
              "Returns inside of nested loops are not supported yet";
            (* If we are inside a loop we need to get rid of the return.

               Note that raising an exception containing the full return
               statement allows us to use its span when moving it after the loop. *)
            if depth = 1 then raise (FoundStatement st) else st
        | _ -> super#visit_statement depth st

      method! visit_Return _ =
        (* The Return case should have been caught by the [visit_statement] method *)
        [%internal_error] span
    end
  in

  (* Map  *)
  let body =
    match f.body with
    | StructuredBody body ->
        StructuredBody { body with body = visitor#visit_block 0 body.body }
    | other -> other
  in

  let f : fun_decl = { f with body } in
  [%ldebug
    let env = Print.crate_to_fmt_env crate in
    "Before/after [update_loops]:\n"
    ^ Print.fun_decl_to_string env "" " " f0
    ^ "\n\n"
    ^ Print.fun_decl_to_string env "" " " f];
  f

(** Inline what comes after an [if then else], a [switch] or a [match], etc.
    under certain conditions, to prevent useless joins from being performed by
    the symbolic execution.

    The main goal of this pass is to improve the quality of the generated code.
*)
let remove_useless_joins (crate : crate) (f : fun_decl) : fun_decl =
  let f0 = f in

  let rec update_block (to_inline : statement list) (block : block) :
      bool * block =
    let can_inline, statements = update_statements to_inline block.statements in
    (can_inline, { block with statements })
  and update_statements (to_inline : statement list) (ls : statement list) :
      bool * statement list =
    match ls with
    | [] -> (true, to_inline)
    | st :: ls -> (
        [%ldebug
          "ls:\n"
          ^ Print.list_to_string ~sep:"\n" (statement_to_string crate) ls];
        let can_inline, ls = update_statements to_inline ls in
        match st.kind with
        | Nop | StorageLive _ | StorageDead _ | PlaceMention _ | Borrowck _
        | Drop (_, _, _, _) -> (can_inline, st :: ls)
        | Panic _
        | UnwindTerminate
        | UndefinedBehavior
        | Return
        | UnwindResume
        | Break _
        | Continue _ -> (true, [ st ])
        | Switch (data, branches) ->
            [%ldebug "Switch: can_inline: " ^ Print.bool_to_string can_inline];
            (* Attempt to inline inside the body *)
            let to_inline, ls = if can_inline then (ls, []) else ([], ls) in
            let update b = snd (update_block to_inline b) in
            let branches = List.map update branches in
            let ls = { st with kind = Switch (data, branches) } :: ls in
            [%ldebug
              "after updating the switch:\n"
              ^ Print.list_to_string ~sep:"\n" (statement_to_string crate) ls];
            (false, ls)
        | Loop loop ->
            (* Update the inside of the loop *)
            (false, { st with kind = Loop (snd (update_block [] loop)) } :: ls)
        | Assign (_, rv) -> (
            (* We allow inlining some assignments (otherwise the pass is too restrictive) *)
            match rv with
            | Use _ | RvRef _ | RawPtr _ | NullaryOp _ | Aggregate _ ->
                (can_inline, st :: ls)
            | BinaryOp _ | UnaryOp _ | Discriminant _ | Repeat _ ->
                (false, st :: ls))
        | SetDiscriminant _ | Assert (_, _, _) | Call (_, _, _) ->
            (false, st :: ls)
        | _ ->
            [%craise] st.span
              ("unsupported statement: " ^ show_statement_kind st.kind))
  in

  let body =
    match f.body with
    | StructuredBody body ->
        StructuredBody { body with body = snd (update_block [] body.body) }
    | other -> other
  in

  let f : fun_decl = { f with body } in
  [%ldebug
    let env = Print.crate_to_fmt_env crate in
    "Before/after [remove_useless_joins]:\n"
    ^ Print.fun_decl_to_string env "" " " f0
    ^ "\n\n"
    ^ Print.fun_decl_to_string env "" " " f];
  f

(** Remove the use of shallow borrows and the storage live/dead instructions.

    Storage live/dead instructions are not used by the symbolic/concrete
    interpreter, so we can safely remove them.

    Shallow borrows are used in early versions of MIR for the sole use of the
    borrow checker (they have no runtime semantics). They are used to prevent
    match guards from changing a discriminant that is being matched on.

    For instance, let's consider the following Rust code:
    {[
      let mut x = (true, true);
      match x {
          (false, _) => 1,
          (true, _) if { x.0 = false; false } => 0,
          (_, true) => 2,
          (true, _) => 3,
      }
    ]}

    If this code was allowed, it would reach an `unreachable_unchecked` code
    path. Rust disallows this by adding a shallow borrow of each place whose
    discriminant is read, and a fake (removed before codegen) read of that
    borrow.

    We discard these in Aeneas. This does allow more code to pass the
    borrow-checker, but the UB is still correctly caught by the
    evaluator/translation hence the translation is still sound. *)
let remove_shallow_borrows_storage_live_dead (crate : crate) (f : fun_decl) :
    fun_decl =
  let f0 = f in
  let filter_in_body (argument_locals : LocalId.Set.t) (body : block) : block =
    let filtered = ref LocalId.Set.empty in

    let filter_shallow (st : statement) : statement list =
      match st.kind with
      | Assign (p, rv) -> (
          match (p.kind, rv) with
          | PlaceLocal var_id, RvRef (_, BShallow, _) ->
              (* Filter *)
              filtered := LocalId.Set.add var_id !filtered;
              []
          | _ -> [ st ])
      | _ -> [ st ]
    in

    let filter_storage (st : statement) : statement list =
      match st.kind with
      | StorageLive _ | Borrowck _ -> []
      | StorageDead loc
        when LocalId.Set.mem loc !filtered
             || LocalId.Set.mem loc argument_locals -> []
      | _ -> [ st ]
    in

    (* Filter the variables *)
    let body = map_statement filter_shallow body in
    let body = map_statement filter_storage body in

    (* Check that the filtered variables have completely disappeared from the body *)
    let check_visitor =
      object
        inherit [_] iter_statement as super

        (* Remember the span of the statement we enter *)
        method! visit_statement _ st = super#visit_statement st.span st

        method! visit_local_id span id =
          [%cassert] span
            (not (LocalId.Set.mem id !filtered))
            "Filtered variables should have completely disappeared from the \
             body"
      end
    in
    check_visitor#visit_block body.span body;

    (* Return the updated body *)
    body
  in

  let body =
    match f.body with
    | StructuredBody body ->
        let argument_locals =
          body.locals.locals |> List.tl
          |> Collections.List.prefix body.locals.arg_count
          |> List.map (fun (var : local) -> var.index)
          |> LocalId.Set.of_list
        in
        StructuredBody
          { body with body = filter_in_body argument_locals body.body }
    | other -> other
  in
  let f = { f with body } in
  [%ldebug
    let env = Print.crate_to_fmt_env crate in
    "Before/after [remove_shallow_borrows]:\n"
    ^ Print.fun_decl_to_string env "" " " f0
    ^ "\n\n"
    ^ Print.fun_decl_to_string env "" " " f];
  f

(** Strip unnecessary [PeTarget] suffixes from function and type names.

    Multi-target extraction appends [PeTarget] to per-target item names to
    disambiguate items that exist for multiple targets.

    For functions: if the function is not behind a target dispatch (its [src] is
    NOT [TargetDependentFun]), there is no ambiguity (the function is not used
    for several targets), so we remove the suffix.

    For types there is no notion of dispatch, meaning we can't use the item
    source. Instead, we compute a multi-set of base names (names without the
    [PeTarget] suffix) if a type has a suffix but its base name only appears
    once, it means there is no collision and the suffix is unnecessary. *)
let strip_unnecessary_target_suffixes (crate : crate) : crate =
  let module NameMap = Map.Make (struct
    type t = Types.name

    let compare = Types.compare_name
  end) in
  let add_name acc name =
    let base = strip_target_suffix name in
    let count =
      match NameMap.find_opt base acc with
      | Some n -> n
      | None -> 0
    in
    NameMap.add base (count + 1) acc
  in
  let get_name base_counts name =
    let base = strip_target_suffix name in
    if base = name then name
    else
      let count =
        match NameMap.find_opt base base_counts with
        | Some n -> n
        | None -> 0
      in
      if count <= 1 then base else name
  in
  (* --- Functions --- *)
  (* We also count how many non-dispatch functions share a base name.

     We shouldn't need to do this, but have to do it because of:
     https://github.com/AeneasVerif/charon/issues/1158

     Generally speaking it's a good way of being defensive against Charon's
     deduplication bugs.
  *)
  let fun_base_counts =
    FunDeclId.Map.fold
      (fun _ (f : fun_decl) acc ->
        match f.src with
        | TargetDependentFun _ -> acc
        | _ -> add_name acc f.item_meta.name)
      crate.fun_decls NameMap.empty
  in
  let fun_decls =
    FunDeclId.Map.map
      (fun (f : fun_decl) ->
        match f.src with
        | TargetDependentFun _ -> f
        | _ ->
            let name = get_name fun_base_counts f.item_meta.name in
            { f with item_meta = { f.item_meta with name } })
      crate.fun_decls
  in
  (* --- Types: strip PeTarget when the base name is unique --- *)
  let type_base_counts =
    TypeDeclId.Map.fold
      (fun _ (td : type_decl) acc -> add_name acc td.item_meta.name)
      crate.type_decls NameMap.empty
  in
  let type_decls =
    TypeDeclId.Map.map
      (fun (td : type_decl) ->
        let name = get_name type_base_counts td.item_meta.name in
        { td with item_meta = { td.item_meta with name } })
      crate.type_decls
  in
  { crate with fun_decls; type_decls }

(** Remove all occurrences of certain compiler-internal marker traits.

    These traits have no semantic content relevant to verification:
    - [Sized], [MetaSized], [PointeeSized]: type size plumbing
    - [Destruct]: carries drop information
    - [Pointee], [Thin]: pointer metadata plumbing
    - [Send], [Sync]: thread-safety markers
    - [Unpin]: pin-projection marker
    - [Tuple]: identifies tuples for use in the [Fn] family of traits
    - [TrivialClone]: internal marker trait used for some optimizations
    - [Allocator]: unstable API for custom allocators, present on Box/Vec/etc
      but not exposed to stable users

    When we will actually need to reason about these, we will capture their
    semantic content through separation logic predicates.

    We filter out the trait declarations, their impls, their associated items,
    and all references (trait refs, clauses, type constraints, parent clauses).
*)
let filter_marker_traits (crate : crate) : crate =
  let pats =
    List.map NameMatcher.parse_pattern
      [
        "core::marker::Sized";
        "core::marker::MetaSized";
        "core::marker::PointeeSized";
        "core::marker::Destruct";
        "core::ptr::metadata::Pointee";
        "core::ptr::metadata::Thin";
        "core::marker::Send";
        "core::marker::Sync";
        "core::marker::Unpin";
        "core::marker::Tuple";
        "core::clone::TrivialClone";
        "core::alloc::Allocator";
      ]
  in
  (* Collect the trait decl ids to filter *)
  let filtered_ids =
    TraitDeclId.Map.fold
      (fun id (decl : trait_decl) acc ->
        if
          List.exists
            (fun pat -> ExtractName.match_name crate pat decl.item_meta.name)
            pats
        then TraitDeclId.Set.add id acc
        else acc)
      crate.trait_decls TraitDeclId.Set.empty
  in
  if TraitDeclId.Set.is_empty filtered_ids then crate
  else
    let is_filtered_id id = TraitDeclId.Set.mem id filtered_ids in
    let is_filtered_ref (tr : poly_trait_ref) : bool =
      is_filtered_id tr.binder_value.trait_decl_ref.id
    in
    let is_filtered_clause (clause : trait_param) : bool =
      is_filtered_id clause.trait.binder_value.id
    in
    let check_not_filtered_type_constraint
        (c : trait_type_constraint region_binder) : unit =
      if is_filtered_id c.binder_value.trait_ref.trait_decl_ref.id then
        let span = c.binder_value.trait_ref.trait_decl_ref in
        [%craise_opt_span] None
          ("Unexpected trait type constraint referencing a filtered marker \
            trait (id: "
          ^ TraitDeclId.to_string span.id
          ^ ")")
    in
    (* Remove the trait decls and their impls from declarations and maps *)
    let filtered_impl_ids =
      TraitImplId.Map.fold
        (fun id (impl : trait_impl) acc ->
          if is_filtered_id impl.impl_trait.id then TraitImplId.Set.add id acc
          else acc)
        crate.trait_impls TraitImplId.Set.empty
    in
    let fun_source_is_filtered (src : fun_source) : bool =
      match src with
      | TraitDefaultFun (trait_ref, _) -> is_filtered_id trait_ref.id
      | TraitImplFun (impl_ref, trait_ref, _, _) ->
          TraitImplId.Set.mem impl_ref.id filtered_impl_ids
          || is_filtered_id trait_ref.id
      | _ -> false
    in
    let global_source_is_filtered (src : global_source) : bool =
      match src with
      | TraitDefaultGlobal (trait_ref, _) -> is_filtered_id trait_ref.id
      | TraitImplGlobal (impl_ref, trait_ref, _, _) ->
          TraitImplId.Set.mem impl_ref.id filtered_impl_ids
          || is_filtered_id trait_ref.id
      | _ -> false
    in
    let filtered_global_ids =
      GlobalDeclId.Map.fold
        (fun id (decl : global_decl) acc ->
          if global_source_is_filtered decl.src then GlobalDeclId.Set.add id acc
          else acc)
        crate.global_decls GlobalDeclId.Set.empty
    in
    let filtered_fun_ids =
      FunDeclId.Map.fold
        (fun id (decl : fun_decl) acc ->
          let initializer_is_filtered =
            match fun_decl_global_initializer decl with
            | None -> false
            | Some global -> GlobalDeclId.Set.mem global.id filtered_global_ids
          in
          if fun_source_is_filtered decl.src || initializer_is_filtered then
            FunDeclId.Set.add id acc
          else acc)
        crate.fun_decls FunDeclId.Set.empty
    in
    let declarations =
      List.filter_map
        (fun (g : declaration_group) ->
          match g with
          | TraitDeclGroup (NonRecGroup id) ->
              if is_filtered_id id then None else Some g
          | TraitDeclGroup (RecGroup ids) ->
              let ids = List.filter (fun id -> not (is_filtered_id id)) ids in
              if ids <> [] then Some (TraitDeclGroup (RecGroup ids)) else None
          | TraitImplGroup (NonRecGroup id) ->
              if TraitImplId.Set.mem id filtered_impl_ids then None else Some g
          | TraitImplGroup (RecGroup ids) ->
              let ids =
                List.filter
                  (fun id -> not (TraitImplId.Set.mem id filtered_impl_ids))
                  ids
              in
              if ids <> [] then Some (TraitImplGroup (RecGroup ids)) else None
          | FunGroup (NonRecGroup id) ->
              if FunDeclId.Set.mem id filtered_fun_ids then None else Some g
          | FunGroup (RecGroup ids) ->
              let ids =
                List.filter
                  (fun id -> not (FunDeclId.Set.mem id filtered_fun_ids))
                  ids
              in
              if ids <> [] then Some (FunGroup (RecGroup ids)) else None
          | GlobalGroup (NonRecGroup id) ->
              if GlobalDeclId.Set.mem id filtered_global_ids then None
              else Some g
          | GlobalGroup (RecGroup ids) ->
              let ids =
                List.filter
                  (fun id -> not (GlobalDeclId.Set.mem id filtered_global_ids))
                  ids
              in
              if ids <> [] then Some (GlobalGroup (RecGroup ids)) else None
          | MixedGroup g -> (
              let is_filtered_item (id : item_id) =
                match id with
                | IdFun id -> FunDeclId.Set.mem id filtered_fun_ids
                | IdGlobal id -> GlobalDeclId.Set.mem id filtered_global_ids
                | IdTraitDecl id -> is_filtered_id id
                | IdTraitImpl id -> TraitImplId.Set.mem id filtered_impl_ids
                | _ -> false
              in
              match g with
              | NonRecGroup id ->
                  if is_filtered_item id then None else Some (MixedGroup g)
              | RecGroup ids ->
                  let ids =
                    List.filter (fun id -> not (is_filtered_item id)) ids
                  in
                  if ids <> [] then Some (MixedGroup (RecGroup ids)) else None)
          | _ -> Some g)
        (Option.get crate.declarations)
    in
    let trait_decls =
      TraitDeclId.Map.filter
        (fun id _ -> not (is_filtered_id id))
        crate.trait_decls
    in
    let trait_impls =
      TraitImplId.Map.filter
        (fun id _ -> not (TraitImplId.Set.mem id filtered_impl_ids))
        crate.trait_impls
    in
    let global_decls =
      GlobalDeclId.Map.filter
        (fun id _ -> not (GlobalDeclId.Set.mem id filtered_global_ids))
        crate.global_decls
    in
    let fun_decls =
      FunDeclId.Map.filter
        (fun id _ -> not (FunDeclId.Set.mem id filtered_fun_ids))
        crate.fun_decls
    in
    let crate =
      {
        crate with
        declarations = Some declarations;
        trait_decls;
        trait_impls;
        global_decls;
        fun_decls;
      }
    in
    let visitor =
      object (self)
        inherit [_] map_crate as super

        method! visit_generic_args env (args : generic_args) =
          let args = super#visit_generic_args env args in
          {
            args with
            trait_refs =
              List.filter (fun tr -> not (is_filtered_ref tr)) args.trait_refs;
          }

        method! visit_generic_params env (params : generic_params) =
          let params = super#visit_generic_params env params in
          List.iter check_not_filtered_type_constraint
            params.trait_type_constraints;
          {
            params with
            trait_clauses =
              List.filter
                (fun c -> not (is_filtered_clause c))
                params.trait_clauses;
          }

        method! visit_trait_ref_kind env (kind : trait_ref_kind) =
          match kind with
          | BuiltinOrAuto (data, parent_refs, types, vtable) ->
              let parent_refs =
                List.filter (fun tr -> not (is_filtered_ref tr)) parent_refs
              in
              let parent_refs =
                List.map
                  (self#visit_region_binder self#visit_trait_ref env)
                  parent_refs
              in
              let types =
                AssocTypeId.Map.map
                  (fun t -> self#visit_trait_assoc_ty_impl env t)
                  types
              in
              let vtable = Option.map (self#visit_global_decl_ref env) vtable in
              BuiltinOrAuto (data, parent_refs, types, vtable)
          | _ -> super#visit_trait_ref_kind env kind

        method! visit_trait_decl env (decl : trait_decl) =
          let decl = super#visit_trait_decl env decl in
          {
            decl with
            implied_clauses =
              List.filter
                (fun c -> not (is_filtered_clause c))
                decl.implied_clauses;
          }

        method! visit_trait_impl env (impl_ : trait_impl) =
          let impl_ = super#visit_trait_impl env impl_ in
          {
            impl_ with
            implied_trait_refs =
              List.filter
                (fun tr -> not (is_filtered_ref tr))
                impl_.implied_trait_refs;
          }
      end
    in
    visitor#visit_crate () crate

(** Under [-core-models-lib], remove the [Eq] marker method (named
    [assert_fields_are_eq] in current rustc, formerly
    [assert_receiver_is_total_eq]) from the [core::cmp::Eq] trait declaration,
    from any impls of [Eq], and drop the corresponding function declarations.
    This is a Rust-only, [#[doc(hidden)]] method with an empty default body that
    Aeneas's own standard library handles via a hand-tuned override; an external
    library like [core_models] doesn't model it, so emitting an impl field for
    it would not typecheck against [core_models]'s [Eq] structure. *)
let filter_eq_assert_fields_method (crate : crate) : crate =
  if not !Config.core_models_lib then crate
  else
    let mctx = NameMatcher.ctx_from_crate crate in
    let pat = NameMatcher.parse_pattern "core::cmp::Eq" in
    let match_config =
      {
        NameMatcher.map_vars_to_vars = true;
        match_with_trait_decl_refs = Config.match_patterns_with_trait_decl_refs;
      }
    in
    let eq_id =
      TraitDeclId.Map.fold
        (fun id (decl : trait_decl) acc ->
          if
            acc = None
            && NameMatcher.match_name mctx match_config pat decl.item_meta.name
          then Some id
          else acc)
        crate.trait_decls None
    in
    match eq_id with
    | None -> crate
    | Some eq_id ->
        (* The method is named [assert_fields_are_eq] in current rustc; older
           versions called it [assert_receiver_is_total_eq]. Match either so the
           pass is robust across charon updates. *)
        let method_names =
          [ "assert_fields_are_eq"; "assert_receiver_is_total_eq" ]
        in
        let eq_decl = TraitDeclId.Map.find eq_id crate.trait_decls in
        let filtered_method_ids =
          TraitMethodId.Map.fold
            (fun mid (m : trait_method binder) acc ->
              if List.mem m.binder_value.name method_names then
                TraitMethodId.Set.add mid acc
              else acc)
            eq_decl.methods TraitMethodId.Set.empty
        in
        if TraitMethodId.Set.is_empty filtered_method_ids then crate
        else
          let trait_decls =
            TraitDeclId.Map.update eq_id
              (function
                | None -> None
                | Some (d : trait_decl) ->
                    Some
                      {
                        d with
                        methods =
                          TraitMethodId.Map.filter
                            (fun mid _ ->
                              not
                                (TraitMethodId.Set.mem mid filtered_method_ids))
                            d.methods;
                      })
              crate.trait_decls
          in
          (* Collect fun_decl_ids backing the filtered methods of every [Eq]
             trait impl, and strip those methods from the impl's method map. *)
          let dropped_fun_decl_ids = ref FunDeclId.Set.empty in
          let trait_impls =
            TraitImplId.Map.map
              (fun (impl : trait_impl) ->
                if impl.impl_trait.id <> eq_id then impl
                else
                  let methods =
                    TraitMethodId.Map.filter
                      (fun mid (m : fun_decl_ref binder) ->
                        if TraitMethodId.Set.mem mid filtered_method_ids then begin
                          dropped_fun_decl_ids :=
                            FunDeclId.Set.add m.binder_value.id
                              !dropped_fun_decl_ids;
                          false
                        end
                        else true)
                      impl.methods
                  in
                  { impl with methods })
              crate.trait_impls
          in
          let fun_decls =
            FunDeclId.Map.filter
              (fun id _ -> not (FunDeclId.Set.mem id !dropped_fun_decl_ids))
              crate.fun_decls
          in
          let declarations =
            List.filter_map
              (fun (g : declaration_group) ->
                match g with
                | FunGroup (NonRecGroup id) ->
                    if FunDeclId.Set.mem id !dropped_fun_decl_ids then None
                    else Some g
                | FunGroup (RecGroup ids) ->
                    let ids =
                      List.filter
                        (fun id ->
                          not (FunDeclId.Set.mem id !dropped_fun_decl_ids))
                        ids
                    in
                    if ids = [] then None else Some (FunGroup (RecGroup ids))
                | MixedGroup g -> (
                    let is_dropped (id : item_id) =
                      match id with
                      | IdFun id -> FunDeclId.Set.mem id !dropped_fun_decl_ids
                      | _ -> false
                    in
                    match g with
                    | NonRecGroup id ->
                        if is_dropped id then None else Some (MixedGroup g)
                    | RecGroup ids ->
                        let ids =
                          List.filter (fun id -> not (is_dropped id)) ids
                        in
                        if ids = [] then None
                        else Some (MixedGroup (RecGroup ids)))
                | _ -> Some g)
              (Option.get crate.declarations)
          in
          let declarations = Some declarations in
          { crate with trait_decls; trait_impls; fun_decls; declarations }

(** Remove from the trait declarations, and from their implementations, the
    methods whose signature carries equality constraints on associated types
    that Charon could not lift.

    This happens for methods which are only callable when the trait's own
    associated type has a given shape, for instance the following methods of
    [core::iter::traits::iterator::Iterator]:
    {[
      fn cloned<'a, T>(self) -> Cloned<Self> where T: Clone, Self: Iterator<Item = &'a T>;
      fn unzip<A, B, FromA, FromB>(self) -> (FromA, FromB) where Self: Iterator<Item = (A, B)>, ...;
    ]}
    The constraint relates the (lifted) type parameter [Self_Item] of the trait
    to types bound by the method: it can not be substituted away in the
    signature of the method field, and we have no way of representing it in the
    pure model of the trait. We used to fail on the whole trait declaration,
    making every use of the trait fail (e.g., every use of [Iterator]).

    Dropping the method is sound: the trait declaration only loses a field. The
    functions implementing the methods (e.g., the default method
    [core::iter::traits::iterator::Iterator::cloned], which Charon calls
    directly when the implementation is known) are kept; only the calls which go
    through the trait (e.g., [I::cloned] where [I] is a generic parameter) fail,
    with an error for the calling function. *)
let filter_constrained_trait_methods (crate : crate) : crate =
  let fmt_env = Print.crate_to_fmt_env crate in
  let has_constraints (m : trait_method binder) : bool =
    m.binder_params.trait_type_constraints <> []
  in
  (* The methods to drop, per trait declaration *)
  let dropped : TraitMethodId.Set.t TraitDeclId.Map.t =
    TraitDeclId.Map.filter_map
      (fun _ (d : trait_decl) ->
        let ids =
          TraitMethodId.Map.fold
            (fun mid m acc ->
              if has_constraints m then TraitMethodId.Set.add mid acc else acc)
            d.methods TraitMethodId.Set.empty
        in
        if TraitMethodId.Set.is_empty ids then None else Some ids)
      crate.trait_decls
  in
  if TraitDeclId.Map.is_empty dropped then crate
  else
    let is_dropped (decl_id : TraitDeclId.id) (mid : TraitMethodId.id) : bool =
      match TraitDeclId.Map.find_opt decl_id dropped with
      | None -> false
      | Some ids -> TraitMethodId.Set.mem mid ids
    in
    let trait_decls =
      TraitDeclId.Map.map
        (fun (d : trait_decl) ->
          let methods =
            TraitMethodId.Map.filter
              (fun mid (m : trait_method binder) ->
                if is_dropped d.def_id mid then begin
                  let constraints =
                    String.concat ", "
                      (List.map
                         (fun (c : trait_type_constraint region_binder) ->
                           Print.trait_type_constraint_to_string fmt_env
                             c.binder_value)
                         m.binder_params.trait_type_constraints)
                  in
                  [%warn] d.item_meta.span
                    ("Dropping the method '" ^ m.binder_value.name
                   ^ "' of trait '"
                    ^ Print.name_to_string fmt_env d.item_meta.name
                    ^ "': its signature has equality constraints on associated \
                       types which can not be lifted (" ^ constraints
                    ^ "). Calls to this method through the trait will fail.");
                  false
                end
                else true)
              d.methods
          in
          { d with methods })
        crate.trait_decls
    in
    let trait_impls =
      TraitImplId.Map.map
        (fun (impl : trait_impl) ->
          let methods =
            TraitMethodId.Map.filter
              (fun mid _ -> not (is_dropped impl.impl_trait.id mid))
              impl.methods
          in
          { impl with methods })
        crate.trait_impls
    in
    { crate with trait_decls; trait_impls }

(* Remove the type aliases from the type declarations and declaration groups *)
let filter_type_aliases (crate : crate) : crate =
  let type_decl_is_alias (ty : type_decl) =
    match ty.kind with
    | Alias _ -> true
    | _ -> false
  in
  (* Whether the declaration group has a single entry that is a type alias.
     Type aliases should not be in recursive groups so we also ensure this doesn't
     happen. *)
  let decl_group_is_single_alias = function
    | TypeGroup (NonRecGroup id) ->
        type_decl_is_alias (TypeDeclId.Map.find id crate.type_decls)
    | TypeGroup (RecGroup ids) ->
        List.iter
          (fun id ->
            let ty = TypeDeclId.Map.find id crate.type_decls in
            if type_decl_is_alias ty then
              [%craise] ty.item_meta.span
                "found a type alias within a recursive group; this is \
                 unexpected")
          ids;
        false
    | _ -> false
  in
  {
    crate with
    type_decls =
      TypeDeclId.Map.filter
        (fun _id ty -> not (type_decl_is_alias ty))
        crate.type_decls;
    declarations =
      Some
        (List.filter
           (fun decl -> not (decl_group_is_single_alias decl))
           (Option.get crate.declarations));
  }

(** Refresh the statement ids to make sure they are unique *)
let refresh_statement_ids (_ : crate) (f : fun_decl) : fun_decl =
  (* Map  *)
  let body =
    match f.body with
    | StructuredBody body ->
        let _, gen_id = StatementId.fresh_stateful_generator () in

        (* Visit the rvalue *)
        let visitor =
          object
            inherit [_] map_statement
            method! visit_statement_id _ _ = gen_id ()
          end
        in

        StructuredBody { body with body = visitor#visit_block () body.body }
    | other -> other
  in
  { f with body }

(** We simplify statements of the shape:
    {[
      x := from_str<'_>(const ("Error"));
      StorageDead ...;
      panic(core::panicking::panic_fmt)

        ~>

      panic(core::panicking::panic_fmt)
    ]}

    as well as:
    {[
      s := &promoted_const;
      x := from_str<'_>(move s);
      StorageDead ...;
      panic(core::panicking::panic_fmt)

        ~>

      panic(core::panicking::panic_fmt)
    ]}

    TODO: remove *)
let simplify_panics (crate : crate) (f : fun_decl) : fun_decl =
  let pats =
    [
      "core::fmt::{core::fmt::Arguments<'a>}::from_str";
      "core::fmt::{core::fmt::Arguments<'a>}::from_str_nonconst";
    ]
  in
  let pats = List.map (fun p -> (NameMatcher.parse_pattern p, ())) pats in
  (* TODO: we shouldn't need to use a names map *)
  let names_map = NameMatcher.NameMatcherMap.of_list pats in
  let match_ctx = Charon.NameMatcher.ctx_from_crate crate in
  let is_from_str (d : fun_decl) =
    let config = ExtractName.default_match_config in
    NameMatcher.NameMatcherMap.mem match_ctx config d.item_meta.name names_map
  in

  let visitor =
    object (self)
      inherit [_] map_statement

      method! visit_block env (block : block) =
        let is_from_str_call (st : statement) : bool =
          match st.kind with
          | Call ({ func = FnOpRegular { kind = Fun fid; _ }; _ }, _, _) -> (
              match FunDeclId.Map.find_opt fid crate.fun_decls with
              | Some decl -> is_from_str decl
              | None -> false)
          | _ -> false
        in

        let rec skip_storage_dead (stl : statement list) : statement list =
          match stl with
          | st :: stl -> (
              match st.kind with
              | StorageDead _ -> skip_storage_dead stl
              | _ -> st :: stl)
          | [] -> []
        in

        let is_str_global_ref (st : statement) : bool =
          match st.kind with
          | Assign
              ( _,
                RvRef
                  ( {
                      kind = PlaceGlobal _;
                      ty = TAdt { builtin = Some TStr; _ };
                    },
                    _,
                    _ ) ) -> true
          | _ -> false
        in

        let rec update (stl : statement list) : statement list =
          match stl with
          | [] -> []
          | st_str :: st0 :: stl
            when is_str_global_ref st_str && is_from_str_call st0 -> (
              match skip_storage_dead stl with
              | ({ kind = Panic _; _ } as st1) :: stl1 ->
                  self#visit_statement env st1 :: update stl1
              | _ -> self#visit_statement env st_str :: update (st0 :: stl))
          | st0 :: stl when is_from_str_call st0 -> (
              match skip_storage_dead stl with
              | st1 :: stl1 -> (
                  match st1.kind with
                  | Panic _ -> self#visit_statement env st1 :: update stl1
                  | _ -> self#visit_statement env st0 :: update stl)
              | [] -> self#visit_statement env st0 :: update stl)
          | st0 :: stl -> self#visit_statement env st0 :: update stl
        in
        { block with statements = update block.statements }
    end
  in

  let body =
    match f.body with
    | StructuredBody body ->
        StructuredBody { body with body = visitor#visit_block () body.body }
    | other -> other
  in
  { f with body }

(** This micro-pass introduces intermediate assignments to access the global
    values in order to simplify the semantics.

    Whenever we access a constant, we introduce a shared borrow and a
    dereference. Ex.:

    {[
      let x = copy C;

        ~~>

      let tmp = &C;
      let x = copy *C;
    ]}

    Remark: we use the crate to lookup the type of the globals.

    TODO: generalize the evaluation of globals in the symbolic interpreter. *)
let decompose_global_accesses (crate : crate) (f : fun_decl) : fun_decl =
  (* Map  *)
  let body =
    match f.body with
    | StructuredBody body -> (
        let new_locals = ref [] in
        let _, gen =
          LocalId.mk_stateful_generator_starting_at_id
            (LocalId.of_int (List.length body.locals.locals))
        in
        let fresh_local ty =
          let local =
            {
              index = gen ();
              (* The types of the locals must have erased regions (this
                 includes the static region) *)
              local_ty = TypesUtils.ty_erase_regions ty;
              name = None;
              span = f.item_meta.span;
              drop_flag_for = None;
            }
          in
          new_locals := local :: !new_locals;
          local.index
        in

        (* Function to decompose the operands in a statement *)
        let decompose_in_statement (st : statement) : statement list =
          let span = st.span in
          let new_statements = ref [] in

          (* Visit the rvalue *)
          let visitor =
            object
              inherit [_] map_statement as super
              method! visit_place _ p = super#visit_place p.ty p

              method! visit_PlaceGlobal ty gref =
                (* Compute the type of the reference *)
                let ref_ty = TRef (RErased, ty, RShared) in

                (* Introduce the intermediate reference *)
                let local_id =
                  let local_id = fresh_local ref_ty in
                  let metadata = Constant mk_unit_const in
                  let st =
                    {
                      span;
                      statement_id = StatementId.zero;
                      kind =
                        Assign
                          ( { kind = PlaceLocal local_id; ty = ref_ty },
                            RvRef
                              ( { kind = PlaceGlobal gref; ty },
                                BShared,
                                metadata ) );
                      comments_before = [];
                    }
                  in
                  new_statements := st :: !new_statements;
                  local_id
                in

                (* Finally we can update the place *)
                PlaceProjection
                  ({ kind = PlaceLocal local_id; ty = ref_ty }, Deref)
            end
          in

          let kind =
            match st.kind with
            | Assign (lv, rv) -> Assign (lv, visitor#visit_rvalue mk_unit_ty rv)
            | Assert ({ cond; expected; check_kind }, on_failure, on_unwind) ->
                let cond = visitor#visit_operand mk_unit_ty cond in
                Assert ({ cond; expected; check_kind }, on_failure, on_unwind)
            | Call (({ func; args; _ } as call), dest, on_unwind) ->
                let func = visitor#visit_fn_operand mk_unit_ty func in
                let args = List.map (visitor#visit_operand mk_unit_ty) args in
                Call ({ call with func; args }, dest, on_unwind)
            | SetDiscriminant _ | StorageLive _ | StorageDead _ | PlaceMention _
            | Drop (_, _, _, _)
            | Panic _
            | UnwindTerminate
            | UndefinedBehavior
            | Return
            | UnwindResume
            | Break _
            | Continue _
            | Nop
            | Switch _
            | Loop _ -> st.kind
            | _ ->
                [%craise] st.span
                  ("unsupported statement: " ^ show_statement_kind st.kind)
          in
          let st = { st with kind } in

          List.rev (st :: !new_statements)
        in

        (* Visit all the statements and decompose the operands *)
        try
          let body_body = map_statement decompose_in_statement body.body in
          StructuredBody
            {
              body with
              body = body_body;
              locals =
                {
                  body.locals with
                  locals = body.locals.locals @ List.rev !new_locals;
                };
            }
        with CFailure error ->
          let mctx = Charon.NameMatcher.ctx_from_crate crate in
          let fmt_env = Print.crate_to_fmt_env crate in
          let name = Print.name_to_string fmt_env f.item_meta.name in
          let name_pattern =
            try
              let c : Charon.NameMatcher.to_pat_config =
                {
                  tgt = TkPattern;
                  use_trait_decl_refs = ExtractName.match_with_trait_decl_refs;
                }
              in
              let pat =
                LlbcAstUtils.name_to_pattern (Some f.item_meta.span) mctx c
                  f.item_meta.name
              in
              Charon.NameMatcher.pattern_to_string { tgt = TkPattern } pat
            with CFailure _ ->
              "(could not compute the name pattern due to a different error)"
          in
          [%save_error_opt_span] error.span
            ("Failure when pre- processing: " ^ name
           ^ "; ignoring its body.\nName pattern: '" ^ name_pattern ^ "'");
          OpaqueBody)
    | other -> other
  in
  { f with body }

(** Charon introduces vtables for the traits which support dyn. We do not want
    to translate the corresponding type and global declarations. Moreover, the
    presence of those declarations leads to mutually recursive groups of traits
    and types. This micro-pass filters these definitions. *)
let remove_vtables (crate : crate) : crate =
  let global_src_is_vtable (src : global_source) : bool =
    match src with
    | VTableInstanceGlobal _ -> true
    | _ -> false
  in
  let fun_src_is_vtable (src : fun_source) : bool =
    match src with
    | VTableShimFun -> true
    | GlobalInitializerFun global -> (
        match GlobalDeclId.Map.find_opt global.id crate.global_decls with
        | Some global -> global_src_is_vtable global.src
        | None -> false)
    | _ -> false
  in
  let type_src_is_vtable (src : type_source) : bool =
    match src with
    | VTableType _ -> true
    | _ -> false
  in

  (* Filter the groups.

     We detect mixed groups which combine trait declarations and their corresponding
     vtable types, and remove the vtable types (and convert the group to a homogeneous
     group if possible). We also filter the globals (and the functions corresponding
     to their implementation) introduced for the vtables.
  *)
  let declarations =
    List.filter_map
      (fun (g : declaration_group) ->
        match g with
        | GlobalGroup g -> (
            (* Filter the vtables *)
            let keep (id : global_decl_id) : bool =
              match GlobalDeclId.Map.find_opt id crate.global_decls with
              | None -> true
              | Some d -> not (global_src_is_vtable d.src)
            in
            match g with
            | RecGroup ids ->
                let ids = List.filter keep ids in
                if ids <> [] then Some (GlobalGroup (RecGroup ids)) else None
            | NonRecGroup id ->
                if keep id then Some (GlobalGroup (NonRecGroup id)) else None)
        | FunGroup g -> (
            (* Filter the vtables *)
            let keep (id : fun_decl_id) : bool =
              match FunDeclId.Map.find_opt id crate.fun_decls with
              | None -> true
              | Some d -> not (fun_src_is_vtable d.src)
            in
            match g with
            | RecGroup ids ->
                let ids = List.filter keep ids in
                if ids <> [] then Some (FunGroup (RecGroup ids)) else None
            | NonRecGroup id ->
                if keep id then Some (FunGroup (NonRecGroup id)) else None)
        | TypeGroup g -> (
            (* Filter the vtables *)
            let keep (id : type_decl_id) : bool =
              match TypeDeclId.Map.find_opt id crate.type_decls with
              | None -> true
              | Some d -> not (type_src_is_vtable d.src)
            in
            match g with
            | RecGroup ids ->
                let ids = List.filter keep ids in
                if ids <> [] then Some (TypeGroup (RecGroup ids)) else None
            | NonRecGroup id ->
                if keep id then Some (TypeGroup (NonRecGroup id)) else None)
        | MixedGroup g -> (
            (* If the group is a mutually recursive group, filter the vtable types
               and check if the resulting group is only made of trait declarations.

               TODO: we should check whether the resulting group is recursive or not.
            *)
            match g with
            | RecGroup ids ->
                let keep (id : type_decl_id) : bool =
                  match TypeDeclId.Map.find_opt id crate.type_decls with
                  | None -> true
                  | Some d -> not (type_src_is_vtable d.src)
                in
                let ids =
                  List.filter
                    (fun (id : item_id) ->
                      match id with
                      | IdType id -> keep id
                      | _ -> true)
                    ids
                in
                (* Note that the resulting group shouldn't be empty, but we can
                   still support this case *)
                if ids = [] then None
                else if
                  List.for_all
                    (fun (id : item_id) ->
                      match id with
                      | IdTraitDecl _ -> true
                      | _ -> false)
                    ids
                then
                  (* There only remains trait ids *)
                  let ids =
                    List.map
                      (fun (id : item_id) ->
                        match id with
                        | IdTraitDecl id -> id
                        | _ -> raise (Failure "Unreachable"))
                      ids
                  in
                  (* If the resulting group is a singleton, check whether
                     it is recursive *)
                  match ids with
                  | [ id ] ->
                      let is_rec =
                        match TraitDeclId.Map.find_opt id crate.trait_decls with
                        | None ->
                            (* don't know so by default we consider it to be recursive *)
                            true
                        | Some d ->
                            (* We count the number of occurrences of the id of the trait
                             decl itself - if it's > 1 then it means it is recursive
                             (there is one occurrence for the [def_id] field) *)
                            let found = ref 0 in
                            let visitor =
                              object (self)
                                inherit [_] iter_trait_decl

                                method! visit_trait_ref_contents _
                                    { kind; trait_decl_ref = _ } =
                                  (* We ignore the [trait_decl_ref] which refer
                                     to the trait declaration itself if this is
                                     an occurrence of [Self] *)
                                  self#visit_trait_ref_kind () kind

                                method! visit_trait_decl_id _ id' =
                                  if id' = id then found := !found + 1
                              end
                            in
                            visitor#visit_trait_decl () { d with vtable = None };
                            !found > 1
                      in
                      if is_rec then Some (TraitDeclGroup (RecGroup [ id ]))
                      else Some (TraitDeclGroup (NonRecGroup id))
                  | _ -> Some (TraitDeclGroup (RecGroup ids))
                else Some (MixedGroup (RecGroup ids))
            | _ -> Some (MixedGroup g))
        | _ -> Some g)
      (Option.get crate.declarations)
  in

  (* *)
  let type_decls =
    TypeDeclId.Map.filter
      (fun _ (d : type_decl) -> not (type_src_is_vtable d.src))
      crate.type_decls
  in

  let global_decls =
    GlobalDeclId.Map.filter
      (fun _ (d : global_decl) -> not (global_src_is_vtable d.src))
      crate.global_decls
  in

  let fun_decls =
    FunDeclId.Map.filter
      (fun _ (d : fun_decl) -> not (fun_src_is_vtable d.src))
      crate.fun_decls
  in

  let trait_decls =
    TraitDeclId.Map.map
      (fun (d : trait_decl) ->
        (* Remove the vtable *)
        { d with vtable = None })
      crate.trait_decls
  in

  {
    crate with
    declarations = Some declarations;
    type_decls;
    global_decls;
    fun_decls;
    trait_decls;
  }

let name_is_valid (n : string) : bool =
  let is_valid_char c =
    (c >= 'a' && c <= 'z')
    || (c >= 'A' && c <= 'Z')
    || (c >= '0' && c <= '9')
    || c = '_'
  in
  String.for_all is_valid_char n

(** The basename introduced by Charon for impl types (see
    https://github.com/AeneasVerif/charon/issues/1013) is an invalid name: we
    detect this case here and use a valid name instead. As it only happens for
    inputs of type `impl Trait` we use `Impl` as a basename. *)
let rename_type_vars (crate : crate) : crate =
  let visitor =
    object
      inherit [_] map_crate as super

      method! visit_generic_params env generics =
        (* Explore the types and rename them *)
        let num_renames =
          List.length
            (List.filter
               (fun (p : type_param) -> not (name_is_valid p.name))
               generics.types)
        in
        let rename =
          if num_renames > 1 then (
            let index = ref 0 in
            fun () ->
              let i = !index in
              index := !index + 1;
              "Impl" ^ string_of_int i)
          else fun () -> "Impl"
        in
        let types =
          List.map
            (fun (p : type_param) ->
              let name = if name_is_valid p.name then p.name else rename () in
              { p with name })
            generics.types
        in
        super#visit_generic_params env { generics with types }
    end
  in
  visitor#visit_crate () crate

(** Simplify calls to:
    - the blanket [IntoIterator::into_iter] implementation (we replace it with
      an assignment)
    - the blanket [TryInto::try_into] implementation (we replace it with a call
      to the [try_from] method of the required [TryFrom] clause)

    TODO: remove once we have partial monomorphization *)
let simplify_trait_calls (crate : crate) : crate =
  (* Create a map from pattern to method *)
  (* Blanket definition for [into_iter] *)
  let into_iter_pat =
    NameMatcher.parse_pattern
      "core::iter::traits::collect::{core::iter::traits::collect::IntoIterator<@I, \
       @Item, @I>}::into_iter"
  in
  (* Blanket definition for [try_into] *)
  let try_into_pat =
    NameMatcher.parse_pattern
      "core::convert::{core::convert::TryInto<@T, @U, @Error>}::try_into"
  in
  let match_pattern = ExtractName.match_name crate in
  let is_blanket_into_iter = match_pattern into_iter_pat in
  let is_blanket_try_into = match_pattern try_into_pat in

  let try_replace_call (super_visit : unit -> statement_kind) (span : Meta.span)
      (call : call) (dest : place) (on_unwind : block) : statement_kind =
    match call.func with
    | FnOpRegular { kind = Fun fid; generics } -> (
        match FunDeclId.Map.find_opt fid crate.fun_decls with
        | Some d
          when List.length generics.trait_refs > 0 && List.length call.args > 0
          ->
            if is_blanket_into_iter d.item_meta.name then (
              (* Replace the call by an assignment *)
              [%sanity_check] span (List.length call.args = 1);
              let arg = Use (List.hd call.args, NoRetag) in
              Assign (dest, arg))
            else if is_blanket_try_into d.item_meta.name then (
              [%ldebug
                "- call: " ^ call_to_string crate call ^ "\n- generics: "
                ^ generic_args_to_string crate generics];
              (* There should be a single trait ref implementing [TryFrom] *)
              match generics.trait_refs with
              | [ trait_ref ] -> (
                  [%sanity_check] span (trait_ref.binder_regions = []);
                  (* There are two cases depending on whether this is an impl or not *)
                  match trait_ref.binder_value.kind with
                  | TraitImpl { id = impl_id; generics = impl_generics } ->
                      (* Lookup the impl to retrieve the method id *)
                      let impl =
                        [%unwrap_with_span] span
                          (TraitImplId.Map.find_opt impl_id crate.trait_impls)
                          "Internal error"
                      in
                      (* The TryFrom trait has a single method (try_from) *)
                      let method_ref =
                        [%unwrap_with_span] span
                          (List.nth_opt
                             (TraitMethodId.Map.values impl.methods)
                             0)
                          "Internal error"
                      in

                      [%sanity_check] span
                        (method_ref.binder_params = empty_generic_params);

                      [%ldebug
                        "- call: " ^ call_to_string crate call
                        ^ "\n- generics: "
                        ^ generic_args_to_string crate generics
                        ^ "\n- impl.generic_params: "
                        ^ generic_params_to_string crate impl.generics
                        ^ "\n- impl_generics: "
                        ^ generic_args_to_string crate impl_generics
                        ^ "\n- method_ref.binder_params: "
                        ^ generic_params_to_string crate
                            method_ref.binder_params
                        ^ "\n- method_ref.binder_value: "
                        ^ fun_decl_ref_to_string crate method_ref.binder_value
                        ^ "\n "];

                      (* Instantiate *)
                      let subst =
                        [%add_loc] Substitute.make_subst_from_generics
                          (Some span) impl.generics impl_generics
                          (UnknownTrait "UNREACHABLE")
                      in
                      let generics =
                        Substitute.generic_args_substitute subst
                          method_ref.binder_value.generics
                      in

                      (* *)
                      let kind = Fun method_ref.binder_value.id in
                      let func = FnOpRegular { kind; generics } in
                      Call ({ call with func }, dest, on_unwind)
                  | _ ->
                      (* TODO: *)
                      super_visit ())
              | _ -> [%internal_error] span)
            else super_visit ()
        | _ -> super_visit ())
    | _ -> super_visit ()
  in

  (* The map visitor to simplify the calls *)
  let visitor =
    object
      inherit [_] map_crate as super

      (* Keep track of the last span *)
      method! visit_statement _ st = super#visit_statement (Some st.span) st

      method! visit_Call span call dest on_unwind =
        try_replace_call
          (fun _ -> super#visit_Call span call dest on_unwind)
          (Option.get span) call dest on_unwind
    end
  in
  let crate = visitor#visit_crate None crate in

  (* Re-compute the set of used trait impls and fun declarations: by simplifying
     the calls we may have filtered some annoying ones

     Remark: the way we explore the crate is slightly approximative below.
     We should improve it.
  *)
  let used_impls = ref TraitImplId.Set.empty in
  let impls_to_explore = ref [] in
  let used_funs = ref FunDeclId.Set.empty in

  (* First explore the transparent functions *)
  let visitor =
    object
      inherit [_] iter_statement

      method! visit_trait_impl_id _ id =
        if not (TraitImplId.Set.mem id !used_impls) then (
          used_impls := TraitImplId.Set.add id !used_impls;
          impls_to_explore := id :: !impls_to_explore)

      method! visit_fun_decl_id _ id =
        used_funs := FunDeclId.Set.add id !used_funs
    end
  in
  FunDeclId.Map.iter
    (fun _ (f : fun_decl) ->
      if f.item_meta.is_local then visitor#visit_fun_decl_id () f.def_id;
      match f.body with
      | StructuredBody body -> visitor#visit_block () body.body
      | TargetDispatchBody targets ->
          List.iter
            (fun ((_ : string), (fdr : Types.fun_decl_ref)) ->
              visitor#visit_fun_decl_id () fdr.id)
            targets
      | _ -> ())
    crate.fun_decls;

  GlobalDeclId.Map.iter
    (fun _ (d : global_decl) -> visitor#visit_constant_expr () d.value)
    crate.global_decls;

  TraitDeclId.Map.iter
    (fun _ (d : trait_decl) ->
      TraitMethodId.Map.iter
        (fun _ (d : trait_method binder) ->
          Option.iter
            (fun (default : fun_decl_ref) ->
              visitor#visit_fun_decl_id () default.id)
            d.binder_value.default)
        d.methods)
    crate.trait_decls;

  (* Add the local trait impls *)
  TraitImplId.Map.iter
    (fun _ (d : trait_impl) ->
      if d.item_meta.is_local then visitor#visit_trait_impl_id () d.def_id)
    crate.trait_impls;

  (* Explore the impls *)
  while !impls_to_explore <> [] do
    let id = List.hd !impls_to_explore in
    impls_to_explore := List.tl !impls_to_explore;
    match TraitImplId.Map.find_opt id crate.trait_impls with
    | None -> ()
    | Some impl ->
        List.iter
          (visitor#visit_region_binder visitor#visit_trait_ref ())
          impl.implied_trait_refs;
        TraitMethodId.Map.iter
          (fun _ (x : fun_decl_ref binder) ->
            visitor#visit_fun_decl_id () x.binder_value.id)
          impl.methods
  done;

  (* Filter the declaration groups we want to extract *)
  let keep_group (gr : declaration_group) : bool =
    match gr with
    | TraitImplGroup (NonRecGroup id) ->
        if TraitImplId.Set.mem id !used_impls then true else false
    | TraitImplGroup (RecGroup ids) ->
        if List.exists (fun id -> TraitImplId.Set.mem id !used_impls) ids then
          true
        else false
    | FunGroup (NonRecGroup id) ->
        if FunDeclId.Set.mem id !used_funs then true else false
    | FunGroup (RecGroup ids) ->
        if List.exists (fun id -> FunDeclId.Set.mem id !used_funs) ids then true
        else false
    | _ -> true
  in
  let declarations =
    Some (List.filter keep_group (Option.get crate.declarations))
  in

  (* *)
  { crate with declarations }

(** Repair the return lifetime of closure trait implementations.

    Charon sometimes fails to retrieve the lifetime constraints between the
    captured state and the output of a closure. When the captured fields use
    exactly one lifetime ['a], this temporary (ad-hoc) fix changes:
    {[
      call_mut<'a, 'b, 'c>(v@1 : &'c mut closure<'a, 'b>) -> &'b T
    ]}
    to:
    {[
      call_mut<'a, 'b, 'c>(v@1 : &'c mut closure<'a, 'b>) -> &'a T
    ]}

    The same repair applies to [call] and [call_once].

    See https://github.com/AeneasVerif/aeneas/issues/804 and
    https://github.com/AeneasVerif/charon/issues/1040.

    TODO: remove once the Charon issue is fixed. *)
let fix_closure_lifetimes (crate : crate) (f : fun_decl) : fun_decl =
  (* Decompose the type of the first argument (it should be the state).
     Look at the captured fields and return the unique lifetime mentioned
     therein, if there is one. Note that the closure adt may have lifetimes
     params not used in its fields. *)
  let find_input_region (ty : ty) =
    match ty with
    | TAdt { id; generics; builtin = None }
    | TRef (_, TAdt { id; generics; builtin = None }, _) -> (
        match TypeDeclId.Map.find_opt id crate.type_decls with
        | Some ({ src = ClosureType _; _ } as decl) -> (
            let fields =
              Substitute.type_decl_get_instantiated_variants_fields_types
                f.item_meta.span decl generics
              |> List.concat_map snd
            in
            let regions = ref RegionSet.empty in
            let visitor =
              object
                inherit [_] iter_ty
                method! visit_region _ r = regions := RegionSet.add r !regions
              end
            in
            List.iter (visitor#visit_ty ()) fields;
            match RegionSet.elements !regions with
            | [ RVar (Free _ as rid) ] -> Some rid
            | _ -> None)
        | _ -> None)
    | _ -> None
  in
  match f.signature.inputs with
  | [] -> f
  | first_input :: _ -> (
      match (find_input_region first_input, f.signature.output) with
      | Some input_rid, TRef (RVar _, ref_ty, kind) ->
          (* TODO: support more cases for the output? *)
          let output = TRef (RVar input_rid, ref_ty, kind) in
          (* Remark: we don't have to remove the region we substitute from the region
             parameters *)
          let signature = { f.signature with output } in
          let f = { f with signature } in
          [%ltrace
            let env = Print.crate_to_fmt_env crate in
            "Updated: " ^ Print.fun_decl_to_string env "" " " f];
          f
      | _, _ -> f)

(** Fill in erased lifetime arguments on closure types in function signatures.

    For example, the user may write:
    {[
      fn f<'a>(x: &'a u8) -> impl Fn() -> u8 + 'a {
        move || *x
      }
    ]}
    Charon resolves the opaque [impl Fn()] return type to the generated closure
    type, but leaves its lifetime argument erased:
    {[
      struct f::closure<'a> {
        _0 : &'a u8,
      }

      fn f<'a>(x : &'a u8) -> make::closure<'_>
    ]}
    The return type should instead be [f::closure<'a>].

    We can repair the signature when it binds exactly one region parameter: in
    that case every erased region argument of a closure type must refer to that
    region. With several region parameters, we cannot determine which lifetime
    the closure captured and leave the signature unchanged. Also note that the
    closure type may be nested inside another type, such as
    [Map<Range<i32>, f::closure<'_>>], so we have to be quite general.

    This complements [fix_closure_lifetimes], which repairs the generated
    closure methods rather than the function creating the closure.

    See https://github.com/AeneasVerif/charon/issues/1040 and
    https://github.com/AeneasVerif/aeneas/issues/1207.

    TODO: remove once the Charon issue is fixed. *)
let fix_closure_signature_regions (crate : crate) (f : fun_decl) : fun_decl =
  match f.generics.regions with
  | [ rp ] ->
      (* Only one region parameter: we can eventually fix *)
      let region = RVar (Free rp.index) in
      let updated = ref false in
      let is_closure_ty (id : TypeDeclId.id) : bool =
        match TypeDeclId.Map.find_opt id crate.type_decls with
        | Some { src = ClosureType _; _ } -> true
        | _ -> false
      in
      let visitor =
        object
          inherit [_] map_ty as super

          method! visit_TAdt env tref =
            let tref =
              if is_closure_ty tref.id then
                let regions =
                  List.map
                    (fun region0 ->
                      match region0 with
                      | RErased ->
                          updated := true;
                          region
                      | _ -> region0)
                    tref.generics.regions
                in
                { tref with generics = { tref.generics with regions } }
              else tref
            in
            super#visit_TAdt env tref
        end
      in
      let inputs = List.map (visitor#visit_ty ()) f.signature.inputs in
      let output = visitor#visit_ty () f.signature.output in
      if !updated then begin
        let signature = { f.signature with inputs; output } in
        let f = { f with signature } in
        [%ltrace
          let env = Print.crate_to_fmt_env crate in
          "Updated: " ^ Print.fun_decl_to_string env "" " " f];
        f
      end
      else f
  | _ -> f

(** Replace the reads of anonymous constants (i.e., the promoted constants) with
    calls to their initializers. Ex.:

    {[
      // Before
      x := copy { promoted_const }

          ~~>

      // After
      tmp := promoted_const ();
      x := move tmp
    ]}

    We need to introduce an auxiliary variable (rather than directly
    transforming the above statement into [x := promoted_const ()]) because the
    anonymous constant may appear anywhere in the statement, and in particular
    inside an arbitrary place. For instance, we may have to read a field of the
    constant through a dereference, like in [x := copy (( *promoted_const).f)]:
    we then generate:
    {[
      tmp := promoted_const ();
      x := copy (( *tmp).f)
    ]}

    This transformation is valid because the initializers of the anonymous
    constants are not allowed to have side effects: evaluating the initializer
    at the place where the constant is read (possibly several times) is thus
    equivalent to reading a value which was computed once and for all.

    We preserve the global declarations of the anonymous constants: we simply
    ignore them at extraction time (the calls to their initializers are later
    inlined, see [PureMicroPassesGeneral.inline_anon_const_initializers]).

    Remark: the new statements all have the id 0: this pass requires to refresh
    the ids later. *)
let anon_consts_to_calls (crate : crate) : crate =
  (* Retrieve the anonymous constants and their initializers *)
  let anon_consts =
    GlobalDeclId.Map.filter_map
      (fun _ (g : global_decl) ->
        match g.global_kind with
        | AnonConst -> Charon.GAstUtils.init_fun_id_of_global g
        | _ -> None)
      crate.global_decls
  in
  let update_fun (f : fun_decl) : fun_decl =
    match f.body with
    | StructuredBody body ->
        let new_locals = ref [] in
        let _, gen =
          LocalId.mk_stateful_generator_starting_at_id
            (LocalId.of_int (List.length body.locals.locals))
        in
        let fresh_local ty =
          let local =
            {
              index = gen ();
              (* The types of the locals must have erased regions (this
                 includes the static region) *)
              local_ty = TypesUtils.ty_erase_regions ty;
              name = None;
              span = f.item_meta.span;
              drop_flag_for = None;
            }
          in
          new_locals := local :: !new_locals;
          local.index
        in
        let update_statement (st : statement) : statement list =
          let span = st.span in
          let new_statements = ref [] in
          (* Introduce a call to the initializer of the anonymous constant, if
             the global is one *)
          let call_initializer (gref : global_decl_ref) (ty : ty) : place option
              =
            match GlobalDeclId.Map.find_opt gref.id anon_consts with
            | Some init_id ->
                let dest = { kind = PlaceLocal (fresh_local ty); ty } in
                let call =
                  {
                    func =
                      FnOpRegular
                        { kind = Fun init_id; generics = gref.generics };
                    args = [];
                    safety = Inherit;
                  }
                in
                let on_unwind =
                  { span; block_id = BlockId.zero; statements = [] }
                in
                new_statements :=
                  {
                    span;
                    statement_id = StatementId.zero;
                    kind = Call (call, dest, on_unwind);
                    comments_before = [];
                  }
                  :: !new_statements;
                Some dest
            | None -> None
          in
          let visitor =
            object
              inherit [_] map_statement as super

              (* The nested statements are handled by [map_statement] *)
              method! visit_block _ b = b

              method! visit_Constant env (cv : constant_expr) =
                match cv.kind with
                | CGlobal gref -> (
                    match call_initializer gref cv.ty with
                    | Some dest -> Move dest
                    | None -> super#visit_Constant env cv)
                | _ -> super#visit_Constant env cv

              method! visit_place env (p : place) =
                match p.kind with
                | PlaceGlobal gref -> (
                    match call_initializer gref p.ty with
                    | Some dest -> dest
                    | None -> super#visit_place env p)
                | _ -> super#visit_place env p
            end
          in
          let st = visitor#visit_statement () st in
          List.rev (st :: !new_statements)
        in
        let body_body = map_statement update_statement body.body in
        let body =
          StructuredBody
            {
              body with
              body = body_body;
              locals =
                {
                  body.locals with
                  locals = body.locals.locals @ List.rev !new_locals;
                };
            }
        in
        { f with body }
    | _ -> f
  in
  { crate with fun_decls = FunDeclId.Map.map update_fun crate.fun_decls }

(** The anonymous constants (i.e., the promoted constants) are replaced with
    calls to their initializers by [anon_consts_to_calls]. The output type of
    those initializers contains erased regions: we replace them with fresh
    region parameters (and update the call sites accordingly) so that we can
    treat them like normal function calls. *)
let fix_anon_const_initializers (crate : crate) (f : fun_decl) : fun_decl =
  let is_anon_const_initializer =
    fun_decl_is_anon_const_initializer crate.global_decls
  in
  (* Count the erased regions in the output of a function *)
  let count_erased (ty : ty) : int =
    let n = ref 0 in
    let visitor =
      object
        inherit [_] iter_ty
        method! visit_RErased _ = incr n
      end
    in
    visitor#visit_ty () ty;
    !n
  in
  (* Update the calls to the anonymous constant initializers *)
  let visitor =
    object
      inherit [_] map_statement as super

      method! visit_fn_ptr env (fn_ptr : fn_ptr) =
        match fn_ptr.kind with
        | Fun fid -> (
            match FunDeclId.Map.find_opt fid crate.fun_decls with
            | Some callee when is_anon_const_initializer callee ->
                let n = count_erased callee.signature.output in
                let regions =
                  fn_ptr.generics.regions @ List.init n (fun _ -> RErased)
                in
                { fn_ptr with generics = { fn_ptr.generics with regions } }
            | _ -> super#visit_fn_ptr env fn_ptr)
        | _ -> super#visit_fn_ptr env fn_ptr
    end
  in
  let body =
    match f.body with
    | StructuredBody body ->
        StructuredBody { body with body = visitor#visit_block () body.body }
    | body -> body
  in
  let f = { f with body } in
  (* Update the signature *)
  if is_anon_const_initializer f then
    let new_regions = ref [] in
    let next_index =
      ref
        (List.fold_left
           (fun n (rp : region_param) -> max n (RegionId.to_int rp.index + 1))
           0 f.generics.regions)
    in
    let visitor =
      object
        inherit [_] map_ty

        method! visit_RErased _ =
          let index = RegionId.of_int !next_index in
          incr next_index;
          new_regions :=
            {
              index;
              name = None;
              variance = VaUnknown;
              mutability = LtUnknown;
              late_bound = false;
            }
            :: !new_regions;
          RVar (Free index)
      end
    in
    let output = visitor#visit_ty () f.signature.output in
    let regions = f.generics.regions @ List.rev !new_regions in
    {
      f with
      signature = { f.signature with output };
      generics = { f.generics with regions };
    }
  else f

(** Drop items marked with hax's [late_skip] attribute.

    Hax annotates several internal helpers — the [const _: () = { … }] wrappers
    around its decoration functions, the [fn future] helper it inserts inside
    every [ensures] block, … — with
    [#[_hax::json("{\"ItemStatus\":{\"Included\":{\"late_skip\":true}}}")]]. The
    marker tells consumers "this item is hax-internal, don't include it in the
    extracted output". This pass acts on that marker by filtering every
    top-level decl list of the {b LLBC} crate, before Pure translation runs —
    that way translation, spec/proof-obligation production and extraction all
    see a consistent crate with no late_skip items.

    The [_hax::json] payload is parsed via {!HaxAttributes.parse_attr}; this
    module just decides whether each item should be kept. *)
module HaxLateSkipFilterPrePass = struct
  module A = LlbcAst
  module T = Types

  (** [true] iff the item should be dropped: it carries [late_skip] and is NOT
      also a decoration fn (i.e. doesn't carry a [Uid]). Decoration fns have
      [late_skip + Uid] but are consumed by {!HaxProducer.produce} *)
  let drop_item (attr_info : Charon.Meta.attr_info) : bool =
    let payloads =
      List.filter_map HaxAttributes.parse_attr attr_info.attributes
    in
    let has_late_skip = List.mem HaxAttributes.Late_skip payloads in
    let has_uid =
      List.exists
        (function
          | HaxAttributes.Uid _ -> true
          | _ -> false)
        payloads
    in
    has_late_skip && not has_uid

  let is_late_skip_fun (decls : A.fun_decl A.FunDeclId.Map.t)
      (id : A.FunDeclId.id) : bool =
    match A.FunDeclId.Map.find_opt id decls with
    | None -> false
    | Some d -> drop_item d.item_meta.attr_info

  let is_late_skip_global (decls : A.global_decl A.GlobalDeclId.Map.t)
      (id : A.GlobalDeclId.id) : bool =
    match A.GlobalDeclId.Map.find_opt id decls with
    | None -> false
    | Some d -> drop_item d.item_meta.attr_info

  let is_late_skip_type (decls : T.type_decl T.TypeDeclId.Map.t)
      (id : T.TypeDeclId.id) : bool =
    match T.TypeDeclId.Map.find_opt id decls with
    | None -> false
    | Some d -> drop_item d.item_meta.attr_info

  let is_late_skip_trait_decl (decls : A.trait_decl T.TraitDeclId.Map.t)
      (id : T.TraitDeclId.id) : bool =
    match T.TraitDeclId.Map.find_opt id decls with
    | None -> false
    | Some d -> drop_item d.item_meta.attr_info

  let is_late_skip_trait_impl (decls : A.trait_impl T.TraitImplId.Map.t)
      (id : T.TraitImplId.id) : bool =
    match T.TraitImplId.Map.find_opt id decls with
    | None -> false
    | Some d -> drop_item d.item_meta.attr_info

  (** Filter the ids inside one [g_declaration_group]. Returns [None] if the
      group becomes empty. *)
  let filter_group (is_dropped : 'id -> bool) (g : 'id A.g_declaration_group) :
      'id A.g_declaration_group option =
    match g with
    | NonRecGroup id -> if is_dropped id then None else Some (NonRecGroup id)
    | RecGroup ids -> (
        match List.filter (fun id -> not (is_dropped id)) ids with
        | [] -> None
        | xs -> Some (RecGroup xs))

  let filter_declaration (crate : A.crate) (d : A.declaration_group) :
      A.declaration_group option =
    let wrap ctor g = Option.map ctor g in
    match d with
    | FunGroup g ->
        wrap
          (fun g -> A.FunGroup g)
          (filter_group (is_late_skip_fun crate.fun_decls) g)
    | GlobalGroup g ->
        wrap
          (fun g -> A.GlobalGroup g)
          (filter_group (is_late_skip_global crate.global_decls) g)
    | TypeGroup g ->
        wrap
          (fun g -> A.TypeGroup g)
          (filter_group (is_late_skip_type crate.type_decls) g)
    | TraitDeclGroup g ->
        wrap
          (fun g -> A.TraitDeclGroup g)
          (filter_group (is_late_skip_trait_decl crate.trait_decls) g)
    | TraitImplGroup g ->
        wrap
          (fun g -> A.TraitImplGroup g)
          (filter_group (is_late_skip_trait_impl crate.trait_impls) g)
    | MixedGroup g ->
        (* A mixed (mutually-recursive, cross-kind) group: dispatch each item to
           the per-kind check, so a late_skip item buried in such a group is
           dropped from the declaration list too (keeping it consistent with the
           filtered [crate.*_decls] maps). *)
        let is_late_skip_item (id : item_id) : bool =
          match id with
          | IdFun id -> is_late_skip_fun crate.fun_decls id
          | IdGlobal id -> is_late_skip_global crate.global_decls id
          | IdType id -> is_late_skip_type crate.type_decls id
          | IdTraitDecl id -> is_late_skip_trait_decl crate.trait_decls id
          | IdTraitImpl id -> is_late_skip_trait_impl crate.trait_impls id
        in
        wrap (fun g -> A.MixedGroup g) (filter_group is_late_skip_item g)

  (** Run the pass on an LLBC crate. *)
  let run (crate : A.crate) : A.crate =
    if not (Config.spec_config_is_hax ()) then crate
    else
      let n_funs_before = A.FunDeclId.Map.cardinal crate.fun_decls in
      let n_globals_before = A.GlobalDeclId.Map.cardinal crate.global_decls in
      let n_types_before = T.TypeDeclId.Map.cardinal crate.type_decls in
      let n_decls_before = List.length (Option.get crate.declarations) in
      let fun_decls =
        A.FunDeclId.Map.filter
          (fun _ (d : A.fun_decl) -> not (drop_item d.item_meta.attr_info))
          crate.fun_decls
      in
      let global_decls =
        A.GlobalDeclId.Map.filter
          (fun _ (d : A.global_decl) -> not (drop_item d.item_meta.attr_info))
          crate.global_decls
      in
      let type_decls =
        T.TypeDeclId.Map.filter
          (fun _ (d : T.type_decl) -> not (drop_item d.item_meta.attr_info))
          crate.type_decls
      in
      let trait_decls =
        T.TraitDeclId.Map.filter
          (fun _ (d : A.trait_decl) -> not (drop_item d.item_meta.attr_info))
          crate.trait_decls
      in
      let trait_impls =
        T.TraitImplId.Map.filter
          (fun _ (d : A.trait_impl) -> not (drop_item d.item_meta.attr_info))
          crate.trait_impls
      in
      let declarations =
        List.filter_map (filter_declaration crate)
          (Option.get crate.declarations)
      in
      let n_dropped_funs = n_funs_before - A.FunDeclId.Map.cardinal fun_decls in
      let n_dropped_globals =
        n_globals_before - A.GlobalDeclId.Map.cardinal global_decls
      in
      let n_dropped_types =
        n_types_before - T.TypeDeclId.Map.cardinal type_decls
      in
      let n_dropped_decls = n_decls_before - List.length declarations in
      let declarations = Some declarations in
      let total =
        n_dropped_funs + n_dropped_globals + n_dropped_types + n_dropped_decls
      in
      if total > 0 then
        [%ldebug
          Printf.sprintf
            "late-skip-pass: dropped %d fn(s), %d global(s), %d type(s), %d \
             decl-group(s)"
            n_dropped_funs n_dropped_globals n_dropped_types n_dropped_decls];
      {
        crate with
        fun_decls;
        global_decls;
        type_decls;
        trait_decls;
        trait_impls;
        declarations;
      }
end

(** Split the mixed declaration groups made only of functions and trait impls.

    Such groups arise when a trait impl is mutually recursive with functions,
    typically when a recursive type implements a trait whose method calls a
    generic function with the impl itself as an argument, e.g.:
    {[
      impl Size for &Tree { fn size(&self) -> usize { Tree::size(self) } }
      impl Size for Tree {
        // calls [size_of] on [&Tree], with [impl Size for &Tree]
        fn size(&self) -> usize { ... }
      }
    ]}
    (derives like [Clone], [PartialEq] or the [tls_codec] ones over recursive
    types produce many of them).

    We can't extract such groups as they are: a trait impl is a record of
    functions, not a function, so it can't appear in a block of mutually
    recursive definitions. Inlining the record wouldn't help either, as the
    recursive functions are then passed to (possibly opaque) higher-order
    functions, and the backends can't prove the termination or monotonicity of
    the definitions.

    Instead, we break the cycles by making some of the methods of the trait
    impls of the group opaque (we drop their bodies, with a warning): the trait
    impl then only depends on the signature of the opaque methods, and the
    remaining functions can be translated as usual after the trait impl. We do
    so greedily, one method at a time, picking the method whose removal leaves
    the smallest number of declarations in mixed strongly connected components,
    until there are none. The group is then replaced by the groups of its
    strongly connected components, in dependency order.

    Groups which contain other kinds of declarations (types, globals, trait
    declarations) are left unchanged.

    Charon doesn't always group together the methods and the impl: a method
    which refers to its own impl (e.g., derived [eq] on a recursive type, or a
    method calling a provided method of the trait on [self]) and the impl which
    contains it are not necessarily in the same group, in which case the method
    is emitted before the impl. We thus first break the mixed cycles over all
    the functions and impls of the crate, in the same way. *)
let split_mixed_fun_impl_groups (crate : crate) : crate =
  let module Scc = SCC.Make (OrderedAnyDeclId) in
  let module IdSet = Scc.S in
  (* The (current) function declarations: we update them when we make methods
     opaque *)
  let cur_fun_decls = ref crate.fun_decls in
  (* The calls to the methods of [Box]/[&T] for [Clone] and [PartialEq] are
     later simplified to calls to the method of the (argument) trait ref (see
     [simplify_trait_calls_visitor] in [PureMicroPassesGeneral]): the instance
     is not used. *)
  let simplified_methods =
    List.map
      (fun (pat, m) ->
        (ExtractName.match_name crate (NameMatcher.parse_pattern pat), m))
      [
        ("alloc::boxed::{core::clone::Clone<Box<@T>>}::clone", "clone");
        ("core::cmp::impls::{core::cmp::PartialEq<&'a @A, &'b @B>}::eq", "eq");
        ("alloc::boxed::{core::cmp::PartialEq<Box<@T>, Box<@T>>}::eq", "eq");
      ]
  in
  (* If the call is one of those, return the method of the impl it calls *)
  let simplified_call_method (call : call) : fun_decl_id option =
    match call.func with
    | FnOpRegular { kind = Fun fid; generics } -> (
        match
          (FunDeclId.Map.find_opt fid crate.fun_decls, generics.trait_refs)
        with
        | Some d, tr :: _ when call.args <> [] -> (
            match
              List.find_opt
                (fun (matches, _) -> matches d.item_meta.name)
                simplified_methods
            with
            | Some (_, mname) -> (
                match tr.binder_value.kind with
                | TraitImpl { id = impl_id; _ } -> (
                    match
                      TraitImplId.Map.find_opt impl_id crate.trait_impls
                    with
                    | None -> None
                    | Some impl ->
                        List.find_map
                          (fun (mid, (b : fun_decl_ref binder)) ->
                            if
                              get_method_name crate impl.impl_trait.id mid
                              = mname
                            then Some b.binder_value.id
                            else None)
                          (TraitMethodId.Map.bindings impl.methods))
                | _ -> None)
            | None -> None)
        | _ -> None)
    | _ -> None
  in
  (* The declarations referenced by a function body or a trait impl *)
  let collect_deps (id : item_id) : IdSet.t =
    let deps = ref IdSet.empty in
    let visitor =
      object (self)
        inherit [_] iter_statement as super
        method! visit_fun_decl_id _ id = deps := IdSet.add (IdFun id) !deps

        method! visit_call env (call : call) =
          match simplified_call_method call with
          | Some mid ->
              deps := IdSet.add (IdFun mid) !deps;
              List.iter (self#visit_operand env) call.args
          | None -> super#visit_call env call

        method! visit_trait_impl_id _ id =
          deps := IdSet.add (IdTraitImpl id) !deps
      end
    in
    (match id with
    | IdFun fid -> (
        match FunDeclId.Map.find_opt fid !cur_fun_decls with
        | None -> ()
        | Some f -> (
            match f.body with
            | StructuredBody body -> visitor#visit_block () body.body
            | TargetDispatchBody targets ->
                List.iter
                  (fun (_, (r : fun_decl_ref)) ->
                    visitor#visit_fun_decl_ref () r)
                  targets
            | _ -> ()))
    | IdTraitImpl iid -> (
        match TraitImplId.Map.find_opt iid crate.trait_impls with
        | None -> ()
        | Some impl ->
            (* We don't visit the [def_id] field: we only want to detect the
               occurrences of the impl in its items *)
            visitor#visit_trait_decl_ref () impl.impl_trait;
            visitor#visit_generic_params () impl.generics;
            List.iter (visitor#visit_poly_trait_ref ()) impl.implied_trait_refs;
            List.iter
              (fun (_, r) -> visitor#visit_global_decl_ref () r)
              (AssocConstId.Map.bindings impl.consts);
            List.iter
              (fun (_, (b : trait_assoc_ty_impl binder)) ->
                visitor#visit_generic_params () b.binder_params;
                visitor#visit_trait_assoc_ty_impl () b.binder_value)
              (AssocTypeId.Map.bindings impl.types);
            List.iter
              (fun (_, (b : fun_decl_ref binder)) ->
                visitor#visit_generic_params () b.binder_params;
                visitor#visit_fun_decl_ref () b.binder_value)
              (TraitMethodId.Map.bindings impl.methods))
    | _ -> ());
    !deps
  in
  (* The in-group methods of an in-group trait impl *)
  let impl_methods (members : IdSet.t) (id : item_id) : item_id list =
    match id with
    | IdTraitImpl iid -> (
        match TraitImplId.Map.find_opt iid crate.trait_impls with
        | None -> []
        | Some impl ->
            List.filter_map
              (fun (_, (b : fun_decl_ref binder)) ->
                let fid = IdFun b.binder_value.id in
                if IdSet.mem fid members then Some fid else None)
              (TraitMethodId.Map.bindings impl.methods))
    | _ -> []
  in
  let is_fun id =
    match id with
    | IdFun _ -> true
    | _ -> false
  in
  let is_mixed (ids : item_id list) : bool =
    List.exists is_fun ids && not (List.for_all is_fun ids)
  in
  let num_mixed (sccs : item_id SCC.sccs) : int =
    SCC.SccId.Map.fold
      (fun _ ids n -> if is_mixed ids then n + List.length ids else n)
      sccs.sccs 0
  in
  (* The functions made opaque *)
  let opaque = ref FunDeclId.Set.empty in
  (* Break the cycles of a dependency graph by making methods opaque. Returns
     the methods made opaque, the new graph and its SCCs. *)
  let break_cycles_in (deps : (item_id * IdSet.t) list) :
      item_id list * (item_id * IdSet.t) list * item_id SCC.sccs =
    (* Remove the outgoing edges of a function (i.e., make it opaque) *)
    let make_opaque deps fid =
      List.map
        (fun (id, d) -> if id = fid then (id, IdSet.empty) else (id, d))
        deps
    in
    let rec break_cycles (made_opaque : item_id list) deps =
      let sccs = Scc.compute deps in
      match
        List.find_opt is_mixed (List.map snd (SCC.SccId.Map.bindings sccs.sccs))
      with
      | None -> (made_opaque, deps, sccs)
      | Some scc -> (
          let scc_set = IdSet.of_list scc in
          let candidates =
            List.concat_map (impl_methods scc_set) scc
            |> List.filter (fun id -> not (List.mem id made_opaque))
          in
          (* Pick the candidate which leaves the smallest number of declarations
             in mixed components (the first one in case of ties) *)
          let best =
            List.fold_left
              (fun best c ->
                let n = num_mixed (Scc.compute (make_opaque deps c)) in
                match best with
                | Some (_, n') when n' <= n -> best
                | _ -> Some (c, n))
              None candidates
          in
          match best with
          | None ->
              (* Shouldn't happen: a mixed component contains a trait impl and
                 a function, so there is a path from the trait impl to one of
                 its methods. *)
              (made_opaque, deps, sccs)
          | Some (c, _) -> break_cycles (c :: made_opaque) (make_opaque deps c))
    in
    break_cycles [] deps
  in
  (* Charon only groups together the declarations it considers mutually
     recursive, and in particular it doesn't consider that a method which refers
     to its own impl (e.g., to call a provided method of the trait on [self])
     is mutually recursive with it: the method is then emitted before the impl,
     and refers to an undefined constant. We thus look for mixed cycles over all
     the functions and impls of the crate, not only inside the groups. *)
  (let ids =
     List.map (fun (id, _) -> IdFun id) (FunDeclId.Map.bindings crate.fun_decls)
     @ List.map
         (fun (id, _) -> IdTraitImpl id)
         (TraitImplId.Map.bindings crate.trait_impls)
   in
   let all = IdSet.of_list ids in
   let deps =
     List.map (fun id -> (id, IdSet.inter (collect_deps id) all)) ids
   in
   let sccs = Scc.compute deps in
   SCC.SccId.Map.iter
     (fun _ scc ->
       if is_mixed scc then begin
         let members = IdSet.of_list scc in
         let sub =
           List.filter_map
             (fun (id, d) ->
               if IdSet.mem id members then Some (id, IdSet.inter d members)
               else None)
             deps
         in
         let made_opaque, _, sccs = break_cycles_in sub in
         if num_mixed sccs = 0 then
           List.iter
             (fun id ->
               match id with
               | IdFun fid -> opaque := FunDeclId.Set.add fid !opaque
               | _ -> ())
             made_opaque
       end)
     sccs.sccs;
   cur_fun_decls :=
     FunDeclId.Map.mapi
       (fun fid (f : fun_decl) ->
         if FunDeclId.Set.mem fid !opaque then { f with body = OpaqueBody }
         else f)
       !cur_fun_decls);
  let split_group (ids : item_id list) : declaration_group list option =
    let members = IdSet.of_list ids in
    let deps =
      List.map (fun id -> (id, IdSet.inter (collect_deps id) members)) ids
    in
    let made_opaque, deps, sccs = break_cycles_in deps in
    if num_mixed sccs > 0 then None
    else begin
      List.iter
        (fun id ->
          match id with
          | IdFun fid -> opaque := FunDeclId.Set.add fid !opaque
          | _ -> ())
        made_opaque;
      let deps = AnyDeclIdMap.of_list deps in
      let groups =
        List.map
          (fun (_, ids) ->
            let is_rec =
              match ids with
              | [ id ] -> IdSet.mem id (AnyDeclIdMap.find id deps)
              | _ -> true
            in
            let funs, impls =
              List.partition_map
                (fun id ->
                  match id with
                  | IdFun id -> Left id
                  | IdTraitImpl id -> Right id
                  | _ -> [%internal_error_opt_span] None)
                ids
            in
            let mk ids =
              if is_rec then RecGroup ids else NonRecGroup (List.hd ids)
            in
            if impls = [] then FunGroup (mk funs) else TraitImplGroup (mk impls))
          (SCC.SccId.Map.bindings sccs.sccs)
      in
      Some groups
    end
  in
  let declarations =
    List.concat_map
      (fun (g : declaration_group) ->
        match g with
        | MixedGroup (RecGroup ids)
          when List.for_all
                 (fun id ->
                   match id with
                   | IdFun _ | IdTraitImpl _ -> true
                   | _ -> false)
                 ids -> (
            match split_group ids with
            | Some groups -> groups
            | None -> [ g ])
        | _ -> [ g ])
      (Option.get crate.declarations)
  in
  (* Drop the bodies of the functions we made opaque *)
  let fun_decls =
    FunDeclId.Map.map
      (fun (f : fun_decl) ->
        if FunDeclId.Set.mem f.def_id !opaque then begin
          let fmt = Print.crate_to_fmt_env crate in
          let name = Print.name_to_string fmt f.item_meta.name in
          warn_and_continue (fun () ->
              [%warn] f.item_meta.span
                ("The body of '" ^ name
               ^ "' is not translated (the function is translated as an opaque \
                  function): it is a method of a trait implementation which is \
                  mutually recursive with functions, which is not supported. \
                  We make the method opaque to break the cycle."));
          { f with body = OpaqueBody }
        end
        else f)
      crate.fun_decls
  in
  { crate with declarations = Some declarations; fun_decls }

(** Remove the regions from the types of function items.

    The type of a function item ([TFnDef], e.g. the type of [E::ty] in
    [v.iter().map(E::ty)]) binds the late-bound regions of the function
    ([for<'a> E::ty<'a>]) and may contain early-bound regions in its generic
    arguments. Charon uses such types when a function item is used as a closure:
    it generates [FnOnce]/[FnMut]/[Fn] implementations for the function item,
    whose methods take the function item as [self]. As a function item is a
    zero-sized value which doesn't contain borrows, its regions are irrelevant
    to the borrow checker and the pure translation, which ignores the regions (a
    function item type is translated to the type of the forward function). But
    they get in the way of the analyses and the symbolic interpreter, which
    don't expect bound regions in the types of values. We remove them. *)
let erase_fn_def_regions (crate : crate) : crate =
  let visitor =
    object
      inherit [_] map_crate as super

      method! visit_TFnDef env (b : fn_ptr region_binder) =
        let b = super#visit_region_binder super#visit_fn_ptr env b in
        let generics = { b.binder_value.generics with regions = [] } in
        TFnDef
          {
            binder_regions = [];
            outlives = [];
            binder_value = { b.binder_value with generics };
          }
    end
  in
  visitor#visit_crate () crate

(** Replace the erased regions in the signatures of the functions with a region
    parameter.

    When it lifts the associated types to type parameters, Charon erases the
    regions of the (normalized) associated types appearing in the signatures.
    For instance, the signature of:
    {[
      fn nodes(&self) -> impl Iterator<Item = &u32> { self.0.iter().flatten() }
    ]}
    is:
    {[
      fn nodes<'a>(&'a N) -> Flatten<Iter<'a, Option<u32>>, &'_ Option<u32>,
                                     &'_ u32, option::Iter<'_, u32>>
    ]}
    The symbolic interpreter can't introduce abstractions for erased regions.

    When the signature has a single region parameter, any region in the
    signature is either this parameter, ['static] or a locally bound region, so
    using the region parameter is a sound over-approximation (the values are
    considered to borrow from the inputs).

    When the signature has several region parameters, we use the shortest of the
    region parameters appearing in the inputs, that is the region parameter
    which is outlived by all the other region parameters appearing in the
    inputs, according to the outlives predicates of the signature (Charon
    includes the implied bounds, e.g. ['a: 'b] for [&'b T<'a>]). For instance,
    [fn leaves<'a, 'b>(&'b AbDiff<'a>) -> impl Iterator<Item = &L>] uses ['b].
    The values of the output can only borrow from the inputs (or be ['static]),
    so their regions outlive this region: considering that they live only as
    long as this region is again an over-approximation. We only do this when the
    signature contains no mutable borrows (only shared borrows, which are never
    given back): with mutable borrows, attaching a borrow to the wrong region
    could attach its given-back value to the wrong backward function. If there
    is no such region, or if there are mutable borrows, the signature is left
    unchanged. *)
let fill_erased_sig_regions (crate : crate) : crate =
  let fill_with (f : fun_decl) (rid : RegionId.id) : fun_decl =
    let has_erased = ref false in
    let visitor =
      object
        inherit [_] map_ty

        method! visit_RErased _ =
          has_erased := true;
          RVar (Free rid)
      end
    in
    let signature = visitor#visit_fun_sig () f.signature in
    if !has_erased then begin
      [%ltrace
        let fmt = Print.crate_to_fmt_env crate in
        "Filled the erased regions in the signature of "
        ^ Print.name_to_string fmt f.item_meta.name];
      { f with signature }
    end
    else f
  in
  (* The shortest region parameter among the ones appearing in the inputs *)
  let shortest_input_region (f : fun_decl) : RegionId.id option =
    let input_regions = ref RegionId.Set.empty in
    let visitor =
      object
        inherit [_] iter_ty

        method! visit_RVar _ var =
          match var with
          | Free rid -> input_regions := RegionId.Set.add rid !input_regions
          | Bound _ -> ()
      end
    in
    List.iter (visitor#visit_ty ()) f.signature.inputs;
    let input_regions = RegionId.Set.elements !input_regions in
    (* The outlives relation between the region parameters *)
    let edges =
      List.filter_map
        (fun (b : outlives_pred region_binder) ->
          match (b.binder_regions, b.binder_value) with
          | [], (RVar (Free long), RVar (Free short)) -> Some (long, short)
          | _ -> None)
        f.generics.outlives
    in
    (* [outlives long short]: reflexive-transitive closure *)
    let rec outlives (visited : RegionId.Set.t) long short =
      long = short
      || List.exists
           (fun (l, s) ->
             l = long
             && (not (RegionId.Set.mem s visited))
             && outlives (RegionId.Set.add s visited) s short)
           edges
    in
    List.find_opt
      (fun r ->
        List.for_all
          (fun r' -> outlives (RegionId.Set.singleton r') r' r)
          input_regions)
      input_regions
  in
  (* Does the signature contain mutable borrows? We look for [&mut] types and
     for the ADTs which may contain mutable borrows: according to the
     mutability analysis of Charon on their region parameters (conservative);
     when it is unknown (e.g., for closures), we look at the fields of the
     type. Opaque types with unknown region mutability, trait objects and
     function pointers are considered to contain mutable borrows. *)
  let rec ty_may_have_mut_borrows (visited : TypeDeclId.Set.t) (ty : ty) : bool
      =
    let visitor =
      object
        inherit [_] iter_ty as super

        method! visit_TRef env r ty kind =
          if kind = RMut then raise Utils.Found;
          super#visit_TRef env r ty kind

        method! visit_TAdt env tref =
          (match tref.builtin with
          | Some _ -> ()
          | None ->
              if
                tref.generics.regions <> []
                && decl_may_have_mut_borrows visited tref.id
              then raise Utils.Found);
          super#visit_TAdt env tref

        method! visit_TDynTrait _ _ = raise Utils.Found
        method! visit_TFnPtr _ _ = raise Utils.Found
      end
    in
    try
      visitor#visit_ty () ty;
      false
    with Utils.Found -> true
  and decl_may_have_mut_borrows (visited : TypeDeclId.Set.t)
      (id : TypeDeclId.id) : bool =
    if TypeDeclId.Set.mem id visited then false
    else
      match TypeDeclId.Map.find_opt id crate.type_decls with
      | None -> true
      | Some decl -> (
          let muts =
            List.map
              (fun (rp : region_param) -> rp.mutability)
              decl.generics.regions
          in
          if List.for_all (fun m -> m = LtShared) muts then false
          else if List.exists (fun m -> m = LtMutable) muts then true
          else
            (* Unknown: look at the fields *)
            let visited = TypeDeclId.Set.add id visited in
            let fields_have_mut (fields : field list) =
              List.exists
                (fun (fd : field) ->
                  ty_may_have_mut_borrows visited fd.field_ty)
                fields
            in
            match decl.kind with
            | Struct fields | Union fields -> fields_have_mut fields
            | Enum variants ->
                List.exists
                  (fun (v : variant) -> fields_have_mut v.fields)
                  variants
            | Alias ty -> ty_may_have_mut_borrows visited ty
            | Opaque | TDeclError _ -> true)
  in
  let sig_may_have_mut_borrows (f : fun_decl) : bool =
    List.exists
      (ty_may_have_mut_borrows TypeDeclId.Set.empty)
      (f.signature.output :: f.signature.inputs)
  in
  let fill (f : fun_decl) : fun_decl =
    match f.generics.regions with
    | [] -> f
    | [ rp ] -> fill_with f rp.index
    | _ ->
        (* With several region parameters, we only fill the erased regions
           when the signature contains no mutable borrows: the values then
           only contain shared borrows, which are not given back, and
           approximating their regions can't make us miss updates. *)
        if sig_may_have_mut_borrows f then f
        else begin
          match shortest_input_region f with
          | None -> f
          | Some rid -> fill_with f rid
        end
  in
  { crate with fun_decls = FunDeclId.Map.map fill crate.fun_decls }

let apply_passes (crate : crate) : crate =
  (* Passes that apply to the whole crate *)
  let crate = erase_fn_def_regions crate in
  let crate = fill_erased_sig_regions crate in
  (* Must be done before [anon_consts_to_calls] *)
  let crate =
    {
      crate with
      fun_decls =
        FunDeclId.Map.map (fix_global_region_args crate) crate.fun_decls;
    }
  in
  let crate = update_array_default crate in
  let crate = anon_consts_to_calls crate in
  (* Passes that apply to individual function bodies *)
  let function_passes =
    [
      ("check_missing_items", check_missing_items);
      ("fix_closure_lifetimes", fix_closure_lifetimes);
      ("fix_closure_signature_regions", fix_closure_signature_regions);
      ("fix_anon_const_initializers", fix_anon_const_initializers);
      ("erase_body_regions", erase_body_regions);
      ("remove_unreachable", remove_unreachable);
      ("update_loop", update_loops);
      ("remove_useless_joins", remove_useless_joins);
      ( "remove_shallow_borrows_storage_live_dead",
        remove_shallow_borrows_storage_live_dead );
      ("simplify_panics", simplify_panics);
      ("decompose_global_accesses", decompose_global_accesses);
      ("refresh_statement_ids", refresh_statement_ids);
    ]
  in
  (* Attempt to apply a pass: if it fails we replace the body by [None] *)
  let apply_function_pass (pass_name : string)
      (pass : crate -> fun_decl -> fun_decl) (f : fun_decl) =
    try
      let f = pass crate f in
      [%ltrace
        let env = Print.crate_to_fmt_env crate in
        "After applying [" ^ pass_name ^ "]:\n"
        ^ Print.fun_decl_to_string env "" " " f];
      f
    with CFailure e ->
      (* The error was already registered, we don't need to register it twice.
         However, we replace the body of the function, and save an error to
         report to the user the fact that we will ignore the function body *)
      let fmt = Print.crate_to_fmt_env crate in
      let name = Print.name_to_string fmt f.item_meta.name in
      [%save_error] f.item_meta.span
        ("Ignoring the body of '" ^ name ^ "' because of previous error");
      let msg =
        Errors.format_error_message_with_file_line e.file e.line e.span e.msg
      in
      { f with body = ErrorBody { span = f.item_meta.span; msg } }
  in
  let fun_decls : fun_decl FunDeclId.Map.t =
    let num_decls = FunDeclId.Map.cardinal crate.fun_decls in
    ProgressBar.with_reporter num_decls "Applied prepasses: " (fun report ->
        FunDeclId.Map.map
          (fun f ->
            [%ltrace
              let env = Print.crate_to_fmt_env crate in
              "Before applying the prepasses:\n"
              ^ Print.fun_decl_to_string env "" " " f];
            let f : fun_decl =
              List.fold_left
                (fun f (name, pass) -> apply_function_pass name pass f)
                f function_passes
            in
            report 1;
            f)
          crate.fun_decls)
  in
  let crate = { crate with fun_decls } in
  let crate = strip_unnecessary_target_suffixes crate in
  let crate = filter_eq_assert_fields_method crate in
  let crate = filter_marker_traits crate in
  let crate = filter_constrained_trait_methods crate in
  let crate = filter_type_aliases crate in
  let crate = HaxLateSkipFilterPrePass.run crate in
  let crate = remove_vtables crate in
  let crate = rename_type_vars crate in
  let crate = simplify_trait_calls crate in
  let crate = split_mixed_fun_impl_groups crate in
  [%ltrace "After pre-passes:\n" ^ Print.crate_to_string crate ^ "\n"];
  crate
