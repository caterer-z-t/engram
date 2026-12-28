//! Anki's engine is called by service and method number. The numbers follow
//! the order of the .proto files, so look them up at build time to stay
//! correct when Anki is updated.

use std::fmt::Write;

use anki_proto_gen::descriptors_path;
use anki_proto_gen::get_services;
use prost_reflect::DescriptorPool;

fn main() {
    let path = descriptors_path();
    println!("cargo:rerun-if-changed={}", path.display());
    let bytes = std::fs::read(path).expect("descriptors are written by anki_proto's build script");
    let pool = DescriptorPool::decode(bytes.as_ref()).unwrap();
    let (_, services) = get_services(&pool);
    let mut out = String::from("pub fn index(name: &str) -> Option<(u32, u32)> { Some(match name {\n");
    for service in &services {
        let short = service.name.trim_start_matches("Backend").trim_end_matches("Service");
        for m in service.trait_methods.iter().chain(&service.delegating_methods) {
            writeln!(out, "\"{short}.{}\" => ({}, {}),", m.name, service.index, m.index).unwrap();
        }
    }
    out.push_str("_ => return None }) }\n");
    let dest = std::path::Path::new(&std::env::var("OUT_DIR").unwrap()).join("methods.rs");
    std::fs::write(dest, out).unwrap();
}
