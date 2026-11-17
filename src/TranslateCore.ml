(** Some utilities for the translation *)

open Contexts
open ExtractName

(** The local logger *)
let log = Logging.translate_log

type trans_ctx = decls_ctx [@@deriving show]

type fun_and_loops = {
  f : Pure.fun_decl;
  loops : Pure.fun_decl list;
  bodies : Pure.fun_decl list;
}

type pure_fun_translation_no_loops = Pure.fun_decl
type pure_fun_translation = fun_and_loops

(** The whole crate, translated to pure. *)
type translated_crate = {
  type_decls : Pure.type_decl list;
  fun_decls : pure_fun_translation list;
  global_decls : Pure.global_decl list;
  trait_decls : Pure.trait_decl list;
  trait_impls : Pure.trait_impl list;
  specs : Spec.spec list;
  proof_obligations : Spec.proof_obligation list;
}

let trans_ctx_to_fmt_env (ctx : trans_ctx) : Print.fmt_env =
  Print.Contexts.decls_ctx_to_fmt_env ctx

let trans_ctx_to_pure_fmt_env (ctx : trans_ctx) : PrintPure.fmt_env =
  PrintPure.decls_ctx_to_fmt_env ctx

let name_to_string (ctx : trans_ctx) =
  Print.name_to_string (trans_ctx_to_fmt_env ctx)

let fun_sig_to_string (ctx : trans_ctx) =
  Charon.Print.fun_sig_to_string (trans_ctx_to_fmt_env ctx) "" "  "

let name_to_simple_name (ctx : trans_ctx) (n : Types.name) : string list =
  let mctx = Charon.NameMatcher.ctx_from_crate ctx.crate in
  name_to_simple_name mctx n

let name_with_generics_to_simple_name (ctx : trans_ctx)
    ?(prefix : Types.name option = None) (name : Types.name)
    (p : Types.generic_params) (g : Types.generic_args) : string list =
  let mctx = Charon.NameMatcher.ctx_from_crate ctx.crate in
  name_with_generics_to_simple_name mctx ~prefix name p g

let name_matcher_expr_to_simple_name span (n : NameMatcher.expr) : string =
  name_matcher_expr_to_extract_name span n

let match_name_find_opt (ctx : trans_ctx) (name : Types.name)
    (m : 'a NameMatcher.NameMatcherMap.t) : 'a option =
  let mctx = NameMatcher.ctx_from_crate ctx.crate in
  ExtractName.NameMatcherMap.find_opt mctx name m

let match_name_with_generics_find_opt (ctx : trans_ctx) (name : Types.name)
    (generics : Types.generic_args) (m : 'a NameMatcher.NameMatcherMap.t) :
    'a option =
  let mctx = NameMatcher.ctx_from_crate ctx.crate in
  ExtractName.NameMatcherMap.find_with_generics_opt mctx name generics m

let trait_name_with_generics_to_simple_name (ctx : trans_ctx)
    ?(prefix : Types.name option = None) (n : Types.name)
    (p : Types.generic_params) (g : Types.generic_args) : string list =
  name_with_generics_to_simple_name ctx ~prefix n p g

let name_to_pattern_string (span : Meta.span option) (ctx : trans_ctx)
    (n : Types.name) : string =
  let mctx = Charon.NameMatcher.ctx_from_crate ctx.crate in
  let c : Charon.NameMatcher.to_pat_config =
    { tgt = TkPattern; use_trait_decl_refs = match_with_trait_decl_refs }
  in
  let pat = LlbcAstUtils.name_to_pattern span mctx c n in
  Charon.NameMatcher.pattern_to_string { tgt = TkPattern } pat

let name_with_generics_to_pattern_string (span : Meta.span option)
    (ctx : trans_ctx) (n : Types.name) (params : Types.generic_params)
    (args : Types.generic_args) : string =
  let mctx = Charon.NameMatcher.ctx_from_crate ctx.crate in
  let c : Charon.NameMatcher.to_pat_config =
    { tgt = TkPattern; use_trait_decl_refs = match_with_trait_decl_refs }
  in
  let pat =
    LlbcAstUtils.name_with_generics_to_pattern span mctx c params n args
  in
  Charon.NameMatcher.pattern_to_string { tgt = TkPattern } pat

(** Is the method [method_name] of the trait declaration named [trait_name]
    filtered out by the [-filter-trait-methods] option? This is the case if the
    option is on and if the trait declaration is described by an external-names
    file (it has an [external_info]) which does not list the method. Trait
    declarations without external info are not affected.

    We look the external info up by name (rather than going through the
    translated trait declarations) because the trait declaration may be
    non-local, hence skipped, and we need this information before translating
    anything. *)
let trait_method_is_filtered (ctx : trans_ctx) (trait_name : Types.name)
    (method_name : string) : bool =
  !Config.filter_trait_impl_methods
  &&
  match
    match_name_find_opt ctx trait_name
      (ExternalNames.external_trait_decls_map ())
  with
  | None -> false
  | Some (info : Pure.external_trait_decl_info) ->
      not (List.exists (fun (n, _) -> n = method_name) info.methods)

(** Is this function declaration a method of a trait impl which is filtered out
    by [-filter-trait-methods]? See {!trait_method_is_filtered}. *)
let fun_decl_is_filtered_trait_method (ctx : trans_ctx) (d : LlbcAst.fun_decl) :
    bool =
  !Config.filter_trait_impl_methods
  &&
  match d.src with
  | TraitImplFun (_, trait_ref, method_id, _) -> (
      match
        Types.TraitDeclId.Map.find_opt trait_ref.id ctx.crate.trait_decls
      with
      | None -> false
      | Some trait_decl -> (
          match
            Types.TraitMethodId.Map.find_opt method_id trait_decl.methods
          with
          | None -> false
          | Some m ->
              trait_method_is_filtered ctx trait_decl.item_meta.name
                m.binder_value.name))
  | _ -> false
